# Claude Usage for Windows

Rainmeter desktop widget สำหรับดู **Claude Code plan usage** (session, weekly และ per-model)
พร้อมคาปิบาร่าใส่หูฟังที่โยก/กะพริบตาจาก sprite animation 8 เฟรม โดยอ่าน OAuth credential
ที่ Claude Code ล็อกอินไว้ในเครื่องนี้ แล้วเรียก endpoint usage เดียวกับที่ Claude Code ใช้เอง

โปรเจกต์นี้ตั้งใจเป็น Windows-native implementation ของแนวคิดจาก
[PanithanNanti/claude-usage-widget](https://github.com/PanithanNanti/claude-usage-widget):
ไม่มี Übersicht, Homebrew หรือ dependency ของ Node.js และไม่ได้เก็บหรือส่ง token ไปที่อื่น
นอกจาก Claude endpoint ผ่าน HTTPS

## ใช้เป็น desktop widget (แนะนำ)

1. ติดตั้ง [Rainmeter](https://www.rainmeter.net/) และเปิดมันอย่างน้อยหนึ่งครั้ง เพื่อให้สร้าง
   folder `Documents\Rainmeter\Skins`.
2. เปิด `ClaudeUsageWidget.exe` แล้วเลือกความเร็ว animation และติ๊ก **Open this widget
   automatically when I sign in** หากต้องการให้มันกลับมาเองทุกครั้งที่เปิดเครื่อง
   (ตัว exe จะติดตั้ง skin และเปิดมันให้)

   หรือใช้ PowerShell installer หากต้องการ:

   ```powershell
   cd E:\ownProj\py\claudeUsage
   powershell -ExecutionPolicy Bypass -File .\Install-RainmeterWidget.ps1
   ```

3. Skin จะเปิดเป็นการ์ดเล็กบน desktop: ลากไปวางจอที่ต้องการได้เลย (รวมถึงจอที่ 2/3),
   คลิก `R` มุมขวาบนเพื่อ refresh ทันที และปล่อยให้ Rainmeter ทำงานใน system tray
   เพื่อคง widget ไว้

widget จะดึงข้อมูลครั้งแรกเมื่อเปิด และทุก 10 นาทีหลังจากนั้น. ตัวละครเป็น sprite 8 เฟรม
โดยค่าเริ่มต้นสลับทุก 250 ms (4 fps); logic usage ทำงานคนละรอบ จึงไม่ได้ยิง API ตาม animation

ปุ่ม `OPTIONS` ที่ด้านล่างของ widget จะเปิด `ClaudeUsageWidget.exe` อีกครั้ง: เลือก
Sleepy (2 fps), Calm (4 fps / ค่าเริ่มต้น), Lively (6 fps) หรือ Fast (8 fps) ได้ทุกเมื่อ
และเปลี่ยนการเปิดอัตโนมัติได้โดยไม่ต้องแก้ไฟล์เอง. เลือกรอบ usage ได้ที่ 30 วินาที
(experimental), 1 นาที, 5 นาที หรือ 10 นาที; ค่าเริ่มต้นปัจจุบันคือ 30 วินาที และเมื่อ
endpoint ตอบ HTTP 429 widget จะพักตาม backoff แล้วใช้ cache ล่าสุดแทน

> หาก installer หา Rainmeter skin folder ไม่เจอ ให้เปิด Rainmeter หนึ่งครั้งก่อน หรือระบุ
> path เอง: `.\Install-RainmeterWidget.ps1 -RainmeterSkinsPath 'D:\Rainmeter\Skins'`

### เปลี่ยนเป็นมาสคอตของตัวเอง

แทนไฟล์ `Rainmeter\ClaudeUsage\@Resources\Images\capy-sprite.png` ด้วย PNG transparent
ขนาด `2172 × 724`: วางตัวละคร 8 ท่าเรียงซ้ายไปขวา (cell กว้างประมาณ 271 px) และให้ตัวละคร
อยู่ในช่วงแนวตั้งประมาณ y=120..600. ไม่ต้องแก้ usage logic หรือ Lua animation เลย

## เปิดเป็น browser dashboard (ทางเลือก)

1. ติดตั้งและล็อกอิน Claude Code ใน Windows account นี้ก่อน (`claude` แล้วทำตามหน้าจอ หากยังไม่เคยล็อกอิน)
2. จาก PowerShell ที่โฟลเดอร์โปรเจกต์ รัน:

   ```powershell
   .\Start-ClaudeUsage.ps1
   ```

3. Browser จะเปิดที่ `http://127.0.0.1:8765/` อัตโนมัติ กดปุ่ม refresh เพื่อ refresh ทันที
   และกด `Ctrl+C` ใน PowerShell เพื่อหยุด dashboard

ถ้า execution policy บล็อกเฉพาะการเรียกครั้งแรก ใช้:

```powershell
powershell -ExecutionPolicy Bypass -File .\Start-ClaudeUsage.ps1
```

ถ้า port 8765 ถูกใช้แล้ว:

```powershell
.\Start-ClaudeUsage.ps1 -Port 8766
```

## คำสั่ง CLI

```powershell
.\claude-usage.ps1
.\claude-usage.ps1 -Json
.\claude-usage.ps1 -Json -Force
```

`-Force` ข้าม cache ปกติได้ แต่จะไม่ฝ่าช่วงพักหลัง HTTP 429 เพื่อไม่ยืด rate limit

## พฤติกรรมและความเป็นส่วนตัว

- หา credential ที่ `%USERPROFILE%\.claude\.credentials.json` ก่อน (รองรับ
  `credentials.json` ด้วย) และเคารพ `CLAUDE_CONFIG_DIR` หากตั้งไว้
- access token ไม่ถูกเขียนลง repo, web page, log หรือ state ของโปรเจกต์
- ข้อมูล usage cache อยู่ที่ `%USERPROFILE%\.claude-usage\usage-cache.json` เท่านั้น
- cache ปกติ 5 นาที (`CU_TTL`) และเมื่อโดน 429 จะพัก 15 นาที (`CU_BACKOFF`)
- ถ้าไม่มีเน็ต/token หมดอายุ จะคงข้อมูล cache ล่าสุดพร้อมสถานะเตือน แทนการล้างการ์ดทิ้ง
- เมื่อ token ใกล้หมดและไม่มี Claude Code process ทำงานอยู่ script จะลอง refresh OAuth
  แล้วเขียนกลับ credential เดิมเฉพาะเมื่อสำเร็จ

ตัวแปรสำหรับทดสอบหรือระบบที่เก็บ credential ไว้ตำแหน่งพิเศษ:

| Variable | Purpose |
| --- | --- |
| `CLAUDE_USAGE_CREDENTIAL_FILE` | path ของ credential JSON ที่ต้องการใช้ |
| `CLAUDE_USAGE_STATE_DIR` | ที่เก็บ cache/backoff (default `%USERPROFILE%\.claude-usage`) |
| `CU_TTL` / `CU_BACKOFF` | วินาทีของ cache และ rate-limit backoff |
| `CLAUDE_USAGE_TOKEN` | token ชั่วคราวสำหรับ automation; อย่าใส่ไว้ในไฟล์หรือ commit |

## หากการ์ดขึ้นเตือน

- **not logged in**: รัน `claude` แล้วล็อกอินให้เสร็จ จากนั้นกด refresh
- **session needs refresh**: เปิด `claude` เพื่อให้ CLI ต่ออายุ/ล็อกอินใหม่ แล้วกด refresh
- **rate limited**: รอให้ครบช่วงพัก; dashboard จะโชว์ cache เดิมหากมี
- **network**: เช็กการเชื่อมต่อ แล้วลองใหม่

## ข้อจำกัดที่เหลือ

ไม่มีงาน implementation ที่ต้องยกไปให้ Claude ทำต่อแล้ว ตัวที่ต้องเกิดบนเครื่องผู้ใช้จริงมีเพียง
ติดตั้ง Rainmeter (สำหรับ widget), Claude Code ต้องล็อกอิน และบัญชีนั้นต้องมี entitlement usage
ให้ endpoint ตอบกลับได้เท่านั้น การตอบกลับจริงจึงต้องทดสอบหลังเปิดด้วยบัญชีของคุณ เพราะ
credential เป็นความลับและไม่ควรถูกคัดลอกเข้ามาใน workspace นี้

## Credits

แรงบันดาลใจและการค้นพบว่า Claude Code ใช้ OAuth usage endpoint มาจาก
[PanithanNanti/claude-usage-widget](https://github.com/PanithanNanti/claude-usage-widget).
โค้ดใน repository นี้เขียนใหม่สำหรับ Windows, Rainmeter และ local browser dashboard.
