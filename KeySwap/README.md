# Smart Thai Keyboard Layout

เครื่องมือ Windows แบบ standalone สำหรับแก้ข้อความภาษาไทยที่พิมพ์ค้างอยู่บนแป้นอังกฤษ โดยรักษาคำอังกฤษจริงในข้อความผสมไว้ ไม่ต้องใช้ AutoHotkey และไม่ต้องติดตั้ง Python

## ใช้งาน

1. เปิด `smart_layout.exe` หนึ่งครั้ง โปรแกรมจะรออยู่เบื้องหลัง
2. กด `Ctrl+F10` เพื่อแปลงข้อความที่เลือก
3. ถ้าไม่ได้เลือกข้อความ โปรแกรมจะส่ง `Ctrl+A` ให้อัตโนมัติแล้วแปลงทั้งหมด

ลงทะเบียนเปิดพร้อม Windows ด้วย `smart_layout.exe --startup install` ยกเลิกด้วย `smart_layout.exe --startup remove` (HKCU Run เฉพาะผู้ใช้ปัจจุบัน) ถ้าย้าย EXE ให้ลงทะเบียนใหม่

## สลับภาษาและคีย์ลัดเพิ่มเติม

- `Left Alt + Left Shift`: กดพร้อมกันแล้วปล่อยเพื่อสลับ English US ↔ Thai Kedmanee รองรับกดปุ่มไหนก่อนก็ได้ กดค้างไม่สลับซ้ำ
- `Ctrl+F10`: Smart ทั้ง EN→TH และ TH→EN (ย้อนเป็นอังกฤษเมื่อได้คำศัพท์ที่รู้จัก)
- `Ctrl+Shift+F10`: บังคับ EN→TH
- `Ctrl+Alt+F10`: บังคับ TH→EN
- `Ctrl+Alt+F12`: ปิดโปรแกรม

ปิด shortcut ของ Windows ที่ Advanced keyboard settings → Input language hot keys → Between input languages → Change Key Sequence → Not Assigned ก่อนใช้ Alt+Shift ของโปรแกรม ไม่ต้องลบภาษาไทยหรืออังกฤษ

ระบบอ่าน layout ของหน้าต่างปัจจุบัน ขอเปลี่ยนเป็นเป้าหมายชัดเจน แล้วตรวจผลจริง ลองซ้ำเป้าหมายเดิมสูงสุด 3 ครั้ง ถ้ายังไม่ได้จะส่งเสียงเตือน รายละเอียดล่าสุดอยู่ที่ `%LOCALAPPDATA%\SmartThaiLayout\last_error.txt` โดยไม่บันทึกข้อความที่พิมพ์

แอปที่รันเป็น administrator อาจไม่รับคำสั่งจาก EXE สิทธิ์ปกติ และบางแอปจัดการภาษาเอง จึงไม่รับประกันทุกแอป Smart เป็น heuristic; คำที่ไม่รู้จักใช้ force mode ได้ Clipboard เดิมคืนได้เฉพาะข้อความ ไม่เก็บรูปภาพ/rich text การ copy ไม่มี selection ใน editor บางตัวจะได้ทั้งบรรทัดแทนที่จะใช้ Auto Ctrl+A

การทดสอบ native ใช้หน้าต่างซ่อนอยู่ จำลองเฉพาะ foreground identity ส่วนการส่งคำขอและอ่าน layout ใช้ Windows API จริง ไม่ใช่การทดสอบกดปุ่มจริงในทุกแอป

การแทนข้อความเป็นการ paste ครั้งเดียว จึงกด `Ctrl+Z` เพื่อย้อนกลับได้ตามปกติ

## Debug และทดสอบ

ดูคะแนนของแต่ละ candidate:

```powershell
python smart_layout.py --debug "l;ylfu8iy["
```

ผลคะแนนจะอยู่ใน `smart_layout_debug.log` และไฟล์นี้จะไม่ถูกสร้างเมื่อไม่ได้เปิด debug

รันชุดทดสอบ:

```powershell
python -m unittest -v
```

เพิ่มศัพท์เทคนิคที่ต้องการรักษาได้ใน `KNOWN_ENGLISH` และปรับ threshold constants ด้านบนของ `smart_layout.py`

## สร้าง EXE ใหม่

EXE ทำงานเป็น background process และลงทะเบียน `Ctrl+F10` ผ่าน Windows API โดยตรง หลังเริ่มโปรแกรมแล้วไม่มีค่าใช้จ่ายจากการเปิด Python ใหม่ในแต่ละครั้ง

```powershell
python -m PyInstaller --noconfirm --clean --onefile --noconsole --name smart_layout smart_layout.py
Copy-Item .\dist\smart_layout.exe .\smart_layout.exe
```
