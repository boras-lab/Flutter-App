import os
# --- MEMORY OPTIMIZATION 1: Prevent VRAM fragmentation ---
os.environ["PYTORCH_CUDA_ALLOC_CONF"] = "expandable_segments:True"

import re
import shutil
import pickle
import mimetypes
import gc
import torch
import requests
import asyncio  
from PIL import Image
from fastapi import FastAPI, UploadFile, File, HTTPException, Form
from googleapiclient.discovery import build
from googleapiclient.http import MediaFileUpload
from google_auth_oauthlib.flow import InstalledAppFlow
from google.auth.transport.requests import Request
import gspread

# --- Stop cuDNN from hoarding workspace memory ---
torch.backends.cudnn.benchmark = False
torch.backends.cudnn.deterministic = True 

from transformers import AutoProcessor, GlmOcrForConditionalGeneration

app = FastAPI(title="Фотографическая Накладная OCR API")

# --- CONCURRENCY LOCK ---
sheet_lock = asyncio.Lock()

# --- Telegram Configuration ---
TELEGRAM_BOT_TOKEN = "8249646431:AAEwZOQUneYm_2l96uIuqmh5KfHwvpVPnwE"
TELEGRAM_CHAT_ID = "7694038650"

def send_telegram_alert(data, drive_file_id, uploader_name):
    """Sends a nicely formatted Markdown message to Telegram."""
    drive_link = f"https://drive.google.com/file/d/{drive_file_id}/view"
    
    message = (
        f"🧾 *Новая Накладная:* {data['nakladnaya']}\n"
        f"🏢 *Поставщик:* {data['postavshik']}\n"
        f"🛒 *Покупатель:* {data['pokupatel']}\n"
        f"🚚 *Авто:* {data['avtomashina']}\n"
        f"👷 *Водитель:* {data['voditel']}\n"
        f"✍️ *Отпустил:* {data['otpustil']}\n"
        f"📦 *Товар:* {data['product_name']}\n"
        f"⚖️ *Количество:* {data['quantity']}\n\n"
        f"👤 *Кто загрузил:* {uploader_name}\n\n" # <-- Added this line
        f"🔗 [Посмотреть фото оригинала]({drive_link})"
    )
    
    url = f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/sendMessage"
    payload = {
        "chat_id": TELEGRAM_CHAT_ID,
        "text": message,
        "parse_mode": "Markdown",
        "disable_web_page_preview": False
    }
    
    try:
        requests.post(url, json=payload)
    except Exception as e:
        print(f"WARNING: Failed to send Telegram message: {e}")


# --- 1. Google Sheets & Drive Setup ---
SCOPE = [
    "https://www.googleapis.com/auth/spreadsheets",
    "https://www.googleapis.com/auth/drive"
]

creds = None
if os.path.exists('token.pickle'):
    with open('token.pickle', 'rb') as token:
        creds = pickle.load(token)

if not creds or not creds.valid:
    if creds and creds.expired and creds.refresh_token:
        creds.refresh(Request())
    else:
        flow = InstalledAppFlow.from_client_secrets_file('client_secret.json', SCOPE)
        creds = flow.run_local_server(port=0)
    with open('token.pickle', 'wb') as token:
        pickle.dump(creds, token)

try:
    client = gspread.authorize(creds)
    drive_service = build('drive', 'v3', credentials=creds)
    
    spreadsheet = client.open_by_url("https://docs.google.com/spreadsheets/d/1NOAeZATlr2yyxRwSnwoNrLmQV4xBPZRxAyD4yKdWgPU/edit?gid=0#gid=0")
    sheet1 = spreadsheet.worksheet("Sheet1") # <-- All updates consolidated here now
            
except Exception as e:
    print(f"WARNING: Google Sheets/Drive initialization failed: {e}")


# --- 2. GLM-OCR GPU Initialization ---
print("Loading GLM-OCR (0.9B) onto RTX 4050...")
model_id = "zai-org/GLM-OCR"
processor = AutoProcessor.from_pretrained(model_id)

model = GlmOcrForConditionalGeneration.from_pretrained(
    model_id,
    device_map="auto",
    torch_dtype=torch.bfloat16 
)


# --- 3. Dynamic Data Parsing Engine ---
def parse_invoice_data_dynamic(text_lines):
    data = {
        'nakladnaya': "Не найдено", 'postavshik': "Не найдено", 'pokupatel': "Не найдено",
        'avtomashina': "Не найдено", 'sklad_name': "Не найдено", 'voditel': "Не найдено",
        'otpustil': "Не найдено",
        'item_idx': "1", 'product_code': "1", 'product_name': "Не найдено", 'quantity': 0.0
    }
    
    clean_lines = []
    for line in text_lines:
        low_line = line.lower()
        if any(bad_word in low_line for bad_word in ["обязует", "тенге", "штраф", "задерж", "оплачивает", "просроч"]):
            continue
        clean_lines.append(line.strip())

    full_blob = "\n".join(clean_lines)
    blob_no_dates = re.sub(r'\b\d{2}[\./]\d{2}[\./]\d{2,4}\b', '', full_blob)

    # Номер накладной
    num_match = re.search(r'(?:№|No|N|Д|A|AN|Ng)?\s*(\d{3,})', blob_no_dates)
    if num_match:
        data['nakladnaya'] = f"Д{num_match.group(1)}"

    # Поставщик и Покупатель
    org_pattern = re.compile(r'\b(ТОО|ИП|АО|ООО|LLP|ЖШС)\b', re.IGNORECASE)
    org_lines = [line for line in clean_lines if org_pattern.search(line) or '"' in line]
    
    cleaned_orgs = []
    for org in org_lines:
        clean = re.sub(r'(Поставщик|Покупатель):?\s*', '', org, flags=re.IGNORECASE).strip()
        if clean and clean not in cleaned_orgs:
            cleaned_orgs.append(clean)
            
    if len(cleaned_orgs) > 0:
        data['postavshik'] = cleaned_orgs[0]
    if len(cleaned_orgs) > 1:
        data['pokupatel'] = cleaned_orgs[1]

    # Автомашина 
    truck_keywords = re.compile(r'(SHACMAN|КАМАЗ|HOWO|НОWО|ХОВО|МАЗ|ЗИЛ|KZ|Гос)', re.IGNORECASE)
    truck_lines = []
    for i, line in enumerate(clean_lines):
        if truck_keywords.search(line):
            truck_lines.append(line)
            if i + 1 < len(clean_lines):
                next_line = clean_lines[i+1]
                if len(next_line) < 20 and not any(k in next_line.lower() for k in ['склад', 'товар', 'код', 'отпустил', 'водитель', '№']):
                    truck_lines.append(next_line)

    if truck_lines:
        seen = set()
        unique_truck_lines = [x for x in truck_lines if not (x in seen or seen.add(x))]
        truck_str = " ".join(unique_truck_lines)
        data['avtomashina'] = re.sub(r'(Автомашина|Гос\.?\s*номер|и\s+марка|марка):?\s*', '', truck_str, flags=re.IGNORECASE).strip()

    # Склад 
    for i, line in enumerate(clean_lines):
        if "склад" in line.lower():
            if line.lower().strip() in ["склад", "склад:"] and i + 1 < len(clean_lines):
                data['sklad_name'] = clean_lines[i+1].strip()
            else:
                data['sklad_name'] = re.sub(r'^Склад:?\s*', '', line, flags=re.IGNORECASE).strip()
            break

    # Водитель
    for i in range(len(clean_lines) - 1, -1, -1):
        if "водител" in clean_lines[i].lower():
            clean_val = re.sub(r'(Водитель|Водител):?\s*', '', clean_lines[i], flags=re.IGNORECASE).strip()
            clean_val = re.split(r'(?i)объязуюсь|обязуюсь|довести|в\s+целости', clean_val)[0]
            clean_val = re.sub(r'[\/_—]', '', clean_val).strip()
            
            if len(clean_val) > 2 and "время" not in clean_val.lower():
                data['voditel'] = clean_val
                break
            elif i + 1 < len(clean_lines):
                next_val = re.sub(r'[\/_—]', '', clean_lines[i+1]).strip()
                next_val = re.split(r'(?i)объязуюсь|обязуюсь|довести|в\s+целости', next_val)[0]
                if len(next_val) > 2 and "время" not in next_val.lower():
                    data['voditel'] = next_val
                    break

    # Отпустил 
    for i, line in enumerate(clean_lines):
        if "отпустил" in line.lower() or "отпускил" in line.lower():
            clean_val = re.sub(r'(Отпустил|Отпускил):?\s*', '', line, flags=re.IGNORECASE).strip()
            clean_val = re.split(r'(?i)получил|попучил|\(', clean_val)[0]
            clean_val = re.sub(r'[\/_—]', '', clean_val).strip()
            if len(clean_val) > 2:
                data['otpustil'] = clean_val
            elif i + 1 < len(clean_lines) and len(clean_lines[i+1]) > 2:
                next_val = re.sub(r'[\/_—]', '', clean_lines[i+1]).strip()
                next_val = re.split(r'(?i)получил|попучил|\(', next_val)[0]
                if "подпись" not in next_val.lower() and len(next_val) > 2:
                    data['otpustil'] = next_val
            break

    # Товар (Бетон)
    concrete_lines = [line for line in clean_lines if "бетон" in line.lower()]
    if concrete_lines:
        inline_idx_match = re.search(r'^(\d+)\s+(\d+)\s+(?=бетон)', concrete_lines[0], flags=re.IGNORECASE)
        if inline_idx_match:
            data['item_idx'] = inline_idx_match.group(1)
            data['product_code'] = inline_idx_match.group(2)
            
        prod_name = re.sub(r'^[\d\s\.\-]+(?=бетон)', '', concrete_lines[0], flags=re.IGNORECASE).strip()
        prod_name = re.sub(r'\s+м3\s*\d+.*$', '', prod_name, flags=re.IGNORECASE).strip()
        prod_name = re.sub(r'\s+м3\s*$', '', prod_name, flags=re.IGNORECASE).strip()
        data['product_name'] = prod_name

    # Количество
    for line in clean_lines:
        strict_match = re.search(r'\b(\d+[\.,]\d+)\b', line)
        if strict_match:
            val = float(strict_match.group(1).replace(',', '.'))
            if val != 1.3:
                data['quantity'] = val

    # Индексы и коды (Внутренний fallback)
    if data['item_idx'] == "1" and data['product_code'] == "1":
        idx_match = re.search(r'\n\s*(\d+)\s*\n\s*(\d+)\s*\n\s*(?:Бетон)', blob_no_dates, re.IGNORECASE)
        if idx_match:
            data['item_idx'] = idx_match.group(1)
            data['product_code'] = idx_match.group(2)

    return data


# --- 4. API Endpoints ---
@app.post("/upload-invoice/")
async def upload_invoice(file: UploadFile = File(...), uploader_name: str = Form(...)):
    if not file.filename.lower().endswith(('.png', '.jpg', '.jpeg')):
        raise HTTPException(status_code=400, detail="Invalid file format.")
    
    temp_file_path = f"temp_{file.filename}"
    with open(temp_file_path, "wb") as buffer:
        shutil.copyfileobj(file.file, buffer)
        
    try:
        # --- MEMORY OPTIMIZATION 2: Image Resizing ---
        with Image.open(temp_file_path) as img:
            img.thumbnail((1024, 1024)) 
            img.save(temp_file_path)

        messages = [
            {
                "role": "user",
                "content": [
                    {"type": "image", "url": temp_file_path},
                    {"type": "text", "text": "Text Recognition:"},
                ],
            }
        ]
        
        inputs = processor.apply_chat_template(
            messages,
            tokenize=True,
            add_generation_prompt=True,
            return_dict=True,
            return_tensors="pt",
        ).to(model.device)
        
        # --- MEMORY OPTIMIZATION 3: Inference Mode ---
        with torch.inference_mode():
            output = model.generate(**inputs, max_new_tokens=1024)
        
        generated_ids = [
            out_ids[len(in_ids):] for in_ids, out_ids in zip(inputs.input_ids, output)
        ]
        raw_text = processor.batch_decode(generated_ids, skip_special_tokens=True)[0]
        print("\n--- GLM-OCR RAW OUTPUT ---\n" + raw_text + "\n--------------------------\n")
        
        # --- MEMORY OPTIMIZATION 4: VRAM Flush ---
        del inputs, output, generated_ids
        torch.cuda.empty_cache()
        gc.collect()
        
        text_lines = [line.strip() for line in raw_text.split('\n') if line.strip()]
        parsed = parse_invoice_data_dynamic(text_lines)
        
        # --- VALIDATION GATE ---
        if parsed['nakladnaya'] == "Не найдено" and parsed['quantity'] == 0.0:
            return {
                "status": "Rejected",
                "message": "OCR failed to detect valid invoice data. Skipping database updates.",
                "data_extracted": parsed
            }
        
        # --- CRITICAL CONCURRENCY SECTION: THREAD-SAFE READ/WRITE ---
        async with sheet_lock:
            all_invoices = [val.strip() for val in sheet1.col_values(1)]
            if parsed['nakladnaya'].strip() in all_invoices:
                return {
                    "status": "Skipped",
                    "message": f"Invoice {parsed['nakladnaya']} already exists.",
                    "data_extracted": parsed
                }

            # Drive Upload
            mime_type, _ = mimetypes.guess_type(temp_file_path)
            FOLDER_ID = "1fLK1Ts2_LTTqmQnjqaHTmISzC2k_7CQ5"
            file_metadata = {
                'name': f"Invoice_{parsed['nakladnaya']}_{file.filename}",
                'parents': [FOLDER_ID] 
            }
            media = MediaFileUpload(temp_file_path, mimetype=mime_type or 'image/jpeg')
            
            drive_file = drive_service.files().create(
                body=file_metadata, 
                media_body=media, 
                fields='id'
            ).execute()
            file_id = drive_file.get('id')
            
            drive_service.permissions().create(
                fileId=file_id,
                body={'type': 'anyone', 'role': 'reader'}
            ).execute()
            
            image_formula = f'=IMAGE("https://drive.google.com/uc?id={file_id}")'
            
            clean_otpustil = parsed['otpustil'] if parsed['otpustil'] != "Не найдено" else ""
            clean_voditel = parsed['voditel'] if parsed['voditel'] != "Не найдено" else ""
            clean_sklad = parsed['sklad_name'] if parsed['sklad_name'] != "Не найдено" else ""

            # --- SINGLE CONSOLIDATED ROW MAP ---
            # Columns A-J: Invoice Header Meta  |  Columns K-N: Product Line Details
            single_unified_row = [
                parsed['nakladnaya'], parsed['postavshik'], parsed['pokupatel'], 
                parsed['avtomashina'], clean_sklad, clean_voditel,
                "", "", image_formula, clean_otpustil,
                parsed['item_idx'], parsed['product_code'], 
                parsed['product_name'], parsed['quantity'],
                uploader_name # <-- Added the employee name here!
            ]

            # Append using explicit range targets to prevent column shifting bugs
            next_row = len(all_invoices) + 1
            sheet1.update(
                range_name=f"A{next_row}:O{next_row}", # <-- Changed range from N to O
                values=[single_unified_row], 
                value_input_option='USER_ENTERED'
            )
        
        # Fire Telegram Alert 
        send_telegram_alert(parsed, file_id, uploader_name) # <-- Pass uploader_name here        
        return {
            "status": "Success",
            "message": f"Processed invoice {parsed['nakladnaya']} comprehensively inside Sheet1.",
            "drive_file_id": file_id,
            "data_extracted": parsed
        }
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Processing Error: {str(e)}")
        
    finally:
        if os.path.exists(temp_file_path):  
            os.remove(temp_file_path)

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)