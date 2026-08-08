# forge-kit — lớp nối giữa n8n và mọi thứ còn lại

Bộ này nằm **ngoài** NeuroForge và ngoài n8n. Sửa thoải mái, không phải build lại gì.

Mục đích: cho n8n điều khiển được NeuroForge, các repo AI, và các phần mềm sáng tạo —
tất cả dưới **một hình dạng duy nhất**, để thêm công cụ thứ 20 cũng dễ như thứ 2.

---

## Ba quy tắc — toàn bộ hợp đồng nằm ở đây

**1. Mọi bước đều là một lệnh, chạy xong thì thoát.**
Không có ngoại lệ. NeuroForge là dịch vụ chạy job dài — adapter của nó tự lo phần hỏi
thăm bên trong. Illustrator là app giao diện không biết báo xong — adapter tự lo phần
chờ file báo hiệu. Từ ngoài nhìn vào, n8n thấy cả hai giống hệt nhau.

**2. stdout chỉ chứa đúng một dòng JSON.**
Mọi log ghi vào file trong thư mục job. Mã thoát 0 là xong, khác 0 là hỏng.

```json
{ "ok": true,  "tool": "upscale-ncnn", "job": "...", "outDir": "...", "files": [ ... ] }
{ "ok": false, "tool": "illustrator",  "job": "...", "error": "..." }
```

**3. Dữ liệu đi qua thư mục job, không đi qua biến trong n8n.**
n8n chỉ chuyền tay nhau **đường dẫn thư mục** — một chuỗi ký tự. File media nặng,
và các công cụ đều đọc ghi đĩa.

Đây là quy tắc quan trọng nhất. Nhờ nó mà **quay lại NeuroForge lần thứ hai, thứ ba**
đều chạy được — lần sau nó chỉ cần đọc lại thư mục là biết chuyện gì đã xảy ra ở giữa.
Và khi bước 5 hỏng, bạn chạy lại đúng bước 5, vì đầu vào của nó vẫn nằm nguyên đó.

---

## Thư mục job

```
jobs/20260806-143000-character-board/
  manifest.json          ← bước nào đã chạy, ra file gì, ở đâu
  run.log                ← nhật ký người đọc được
  in/                    ← nguyên liệu ban đầu
  steps/
    01-neuroforge/       ← mỗi bước một thư mục, đánh số theo thứ tự
    02-upscale-ncnn/
    03-illustrator/
  out/                   ← thành phẩm cuối
```

`manifest.json` là thứ gắn kết mọi thứ. Mỗi adapter ghi vào đó bước mình vừa làm.
Bước sau đọc ra để biết lấy file ở đâu — **không bước nào phải viết cứng đường dẫn**.

Nếu không chỉ định đầu vào, adapter tự lấy đầu ra của bước liền trước. Nên chuỗi
n8n thông thường chỉ cần chuyền `-Job`, không cần chuyền gì khác.

---

## n8n gọi như thế nào

Dùng node **Execute Command**. Chỉ có ba dạng lệnh.

**Tạo job — node đầu tiên của mọi workflow:**

```
powershell -NoProfile -ExecutionPolicy Bypass -File "D:\Neuro-N8n-Selorson-MultiApp\forge-kit\adapters\new-job.ps1" -Name character-board
```

**Gọi NeuroForge:**

```
powershell -NoProfile -ExecutionPolicy Bypass -File "...\adapters\neuroforge.ps1" -Job "<job>" -WorkflowId 3
```

**Gọi bất kỳ công cụ nào khác:**

```
powershell -NoProfile -ExecutionPolicy Bypass -File "...\adapters\run-tool.ps1" -Tool upscale-ncnn -Job "<job>" -Params "{\"scale\":4,\"model\":\"realesrgan-x4plus\"}"
```

Đổi `-Tool` là đổi công cụ. Illustrator, After Effects, Blender, DaVinci, ffmpeg đều
gọi bằng đúng một dòng đó — chỉ khác tên.

---

## Thêm phần mềm mới: sửa `tools.json`, không viết script

Đây là điểm mấu chốt của cả bộ. Muốn nối thêm một phần mềm, **thêm một mục vào
`tools.json`** là xong:

```json
"toolMoi": {
  "label": "Tên phần mềm",
  "kind": "cli",
  "exe": "{{cfg:duongDanTrongConfig}}",
  "args": ["-input", "{{in}}", "-output", "{{out}}"],
  "timeoutSec": 1800
}
```

Biến dùng được: `{{job}}` `{{in}}` `{{out}}` `{{p:thamSố}}` `{{cfg:khoáTrongConfig}}`.

Chỉ có hai loại:

- **`kind: "cli"`** — chạy xong tự thoát. Mã thoát cho biết thành hay bại.
  Gồm mọi repo Python, Blender chế độ `-b`, ffmpeg, `aerender`, Media Encoder, Reaper.
- **`kind: "gui"`** — mở giao diện, không tự báo xong. Phải khai thêm `waitFor` trỏ tới
  file mà script sẽ ghi ra khi hoàn tất. Gồm Illustrator, Premiere, After Effects khi
  dùng để dựng comp.

`tools.json` đã khai sẵn cả những phần mềm **chưa cài trên máy này** — After Effects,
Premiere, Media Encoder, DaVinci, Reaper, ffmpeg và cả 6 repo AI. Cài tới đâu thì sửa
đường dẫn trong `config.json` tới đó. Chưa cài mà lỡ gọi thì adapter báo *"Chưa cài hoặc
sai đường dẫn"* rõ ràng, chứ không hỏng khó hiểu.

---

## Một dây chuyền đầy đủ trông thế nào

Ví dụ có mặt cả những phần mềm bạn chưa cài — cứ hình dung là đã có:

| # | Node n8n | Làm gì |
|---|---|---|
| 1 | Telegram Trigger | Bạn bấm nút từ điện thoại |
| 2 | `new-job.ps1` | Tạo thư mục job, trả về đường dẫn |
| 3 | `neuroforge.ps1 -WorkflowId 3` | Claude Pilot sinh prompt, Google Flow sinh ảnh, sinh luôn file `.jsx` |
| 4 | `run-tool.ps1 -Tool upscale-ncnn` | Nâng ảnh lên 4K |
| 5 | `run-tool.ps1 -Tool illustrator` | Chạy `.jsx`, dàn trang, xuất `.ai` + `.png` + `.pdf` |
| 6 | `run-tool.ps1 -Tool instantmesh` | Ảnh nhân vật thành mô hình 3D |
| 7 | `run-tool.ps1 -Tool blender` | Đóng gói `.glb` nén Draco, trục +Y |
| 8 | `neuroforge.ps1 -WorkflowId 7` | Quay lại NeuroForge viết lời bình |
| 9 | `run-tool.ps1 -Tool resemble` | Làm sạch giọng đọc |
| 10 | `run-tool.ps1 -Tool audio-vst` | Master bằng FabFilter / iZotope, chạy ngầm không cần DAW |
| 11 | `run-tool.ps1 -Tool aftereffects-script` | Dựng comp |
| 12 | `run-tool.ps1 -Tool aftereffects` | `aerender` xuất video, chạy nền thật |
| 13 | `run-tool.ps1 -Tool rife` | Nội suy lên 60fps |
| 14 | Telegram | Báo xong, gửi kèm ảnh xem trước |

Bước 3 và bước 8 đều là NeuroForge — **quay lại lần hai không cần thu xếp gì thêm**,
vì trạng thái nằm trong thư mục job chứ không nằm trong app.

---

## Nối nhiều workflow với nhau trong n8n

Đừng dồn 14 bước vào một canvas. Chia thành các workflow nhỏ theo mảng việc —
`hinh-anh`, `3d`, `audio`, `video` — rồi dùng node **Execute Sub-workflow** để gọi nhau.

Điều duy nhất cần chuyền giữa các workflow là **đường dẫn job**. Vì mọi trạng thái nằm
trong thư mục đó, workflow con không cần biết gì về workflow cha.

Nhờ vậy bạn dựng được thư viện quy trình dùng lại: một workflow "nâng ảnh 4K" viết một
lần, mọi dây chuyền khác gọi vào.

---

## Cài đặt

1. Chép `config.example.json` thành `config.json`, sửa đường dẫn cho đúng máy.
2. Đặt một chuỗi ngẫu nhiên dài vào `neuroforge.token` — **và đặt đúng chuỗi đó trong
   NeuroForge**. Xem `NEUROFORGE-API.md`.
3. Thêm bốn địa chỉ vào NeuroForge, build, tag. Đây là **phần duy nhất** phải làm ở máy
   có mã nguồn.
4. Trong n8n, tạo workflow theo bảng ở trên.

`config.json` và `jobs/` không đẩy lên git — đã có sẵn `.gitignore`.

---

## Vài điều đã kiểm chứng trên máy này, ghi lại để khỏi vấp

**Không chạy song song hai việc dùng GPU.** `run-tool.ps1` tự xếp hàng cho mọi công cụ
có `gpu: true`. InstantMesh một mình đã ăn gần hết 16GB VRAM — chạy chồng là cả hai
cùng chết.

**Illustrator không có chế độ chạy nền.** Nó sẽ bật giao diện lên. Cần phiên Windows
đang đăng nhập và **màn hình không khoá**. Nhưng NeuroForge vốn cũng cần đúng điều kiện
đó để lái trình duyệt bằng Playwright — nên Illustrator không đòi hỏi gì thêm.

**FL Studio không nối được.** Nó không có lệnh render dòng lệnh, không có chế độ chạy
nền. Muốn tự động hoá audio thì dùng Reaper, hoặc bỏ hẳn DAW và nạp VST3 trực tiếp bằng
Python — đó là `audio-vst` trong `tools.json`.

**Upscayl và Real-ESRGAN là cùng một thứ.** `upscayl-bin.exe` chính là
`realesrgan-ncnn-vulkan` bọc giao diện. Bản ncnn chạy được ngay trên card tích hợp,
bản Python cần CUDA nhưng nhiều tuỳ chọn hơn — để dành cho máy 4080. Đổi giữa hai bản
chỉ là đổi `-Tool` từ `upscale-ncnn` sang `upscale-py`.
