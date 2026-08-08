# Lộ trình nối n8n với NeuroForge và các phần mềm

> Cập nhật 08/08/2026. Chỉ bàn phần **kết nối**. Nội dung từng workflow làm gì thì xây sau.
>
> Chạy `adapters\kiem-tra.ps1` bất cứ lúc nào để biết hiện đang đứng ở đâu.

---

## Phần 1 — Đã làm được gì

### Nền móng forge-kit — xong và đã chạy thử thật

| Thứ | Trạng thái |
|---|---|
| Hợp đồng 3 quy tắc (`README.md`) | Xong |
| Thư mục job + `manifest.json` + nhật ký (`lib/common.ps1`) | Xong |
| `new-job.ps1` | **Đã chạy thử** — tạo job, ghi manifest |
| `run-tool.ps1` — bộ chạy chung mọi công cụ | **Đã chạy thử** — upscale thật 300×150 → 1200×600 trong 13 giây, **trên card Intel tích hợp, không cần CUDA** |
| Nối bước tự động (bước sau lấy đầu ra bước trước) | **Đã chạy thử** — không cần chỉ định đầu vào |
| Đường lỗi: chưa cài / sai tên / sai phiên bản | **Đã chạy thử** — đều báo rõ ràng |
| `neuroforge.ps1` | Viết xong, đã thử phần chặn lệch phiên bản |
| Danh bạ 17 công cụ (`tools.json`) | Xong, gồm cả phần mềm chưa cài |
| Xếp hàng GPU (không cho 2 job GPU chạy chồng) | Xong |
| Workflow n8n mẫu | Xong, nhập được ngay |
| `kiem-tra.ps1` — soi toàn bộ mắt xích | **Đã chạy thử** |

### NeuroForge v1.0.0 — đã build, cài đặt và chạy thật

Thêm 4 địa chỉ `/api/run*` cộng khoá token. Engine workflow chạy ở
**frontend** chứ không ở Rust, nên phải làm cầu nối hai chiều — Rust làm hộp thư, frontend
làm thợ. Chi tiết trong `NEUROFORGE-API.md`.

**Đã build v1.0.0** (EXE 516MB + MSI 382MB), đã cài đặt lên máy.
Đường dẫn: `C:\Users\phamh\AppData\Local\NeuroForge\neuroforge.exe`

### n8n — chuyển sang bản cài sạch, xong

- Sao lưu dữ liệu, cài `n8n@2.26.0` toàn cục (ghim đúng phiên bản để `E:\n8n` còn là đường lùi)
- Kiểm chứng: 4 workflow và 3 credentials **còn nguyên**, số migration không đổi
- Khôi phục tài khoản đăng nhập, đặt lại mật khẩu
- Sửa `start_n8n_tunnel.ps1` gọi bản cài sạch

### Một kết quả đo được đáng lưu ý

Workflow n8n cũ **gần như không lỗi thời**: gọi 89 đường dẫn, 84 cái vẫn còn. Năm cái
"hỏng" là `/api/forge/channels*` — **chưa từng tồn tại trong code**, chỉ có trong tài liệu.
Nên **không cần dựng lại bộ node preset**.

---

## Phần 2 — Chưa làm

| Việc | Trạng thái |
|---|---|
| ~~Chạy thử 4 địa chỉ mới~~ | ✅ Đã build v1.0.0 và cài đặt |
| ~~Build + tag bản NeuroForge mới~~ | ✅ Xong |
| Đặt `api_token` | Bỏ qua (chạy local, chưa mở tunnel) |
| ~~Repo git cho forge-kit~~ | ✅ https://github.com/Selorson/Forge-Kit.git |
| Môi trường Python cho 6 repo + model weights | ❌ Chặn mọi công cụ AI |
| Cài ffmpeg | ❌ Chặn phần video |
| ~~Quy ước cho file `.jsx` sinh tự động~~ | ✅ JSX template cố định, không cần AI |
| Xử lý `My workflow` (bãi 91 node preset) | Không chặn, chỉ rối mắt |

---

## Phần 3 — Sáu giai đoạn

Mỗi giai đoạn có **mốc nghiệm thu** rõ ràng. Chưa đạt mốc thì đừng sang giai đoạn sau —
đó là cách duy nhất để khi hỏng còn biết hỏng ở đâu.

---

### Giai đoạn 1 — Nối được NeuroForge  ✅ XONG

- ✅ Build NeuroForge v1.0.0 (EXE + MSI), đã cài đặt
- ✅ 4 API endpoints `/api/run*` hoạt động
- ✅ n8n workflow kiểm tra health → gửi lệnh → polling → báo kết quả
- ⏭ `api_token` bỏ qua khi chạy local (chưa mở tunnel ra ngoài)

---

### Giai đoạn 2 — Một dây chuyền hoàn chỉnh chạy được  ✅ CƠ BẢN XONG

Dây chuyền đã chạy được:
n8n → kiểm tra API → gửi lệnh → NeuroForge (Claude Pilot → ChatGPT Pilot → **Streaming Upscale 4K** → Illustrator JSX) → báo kết quả.

- ✅ n8n workflow nhập thành công, polling hoạt động
- ✅ Streaming Upscale: upscale ngay mỗi tấm vừa tạo xong (không chờ hết)
- ✅ JSX template cố định (0 token AI, tức thì)
- ✅ Open prompts gộp vào 1 tấm "details" (16:9) → luôn 15 tấm cố định
- ⚠️ Telegram trigger chưa nối — hiện chỉ kích hoạt thủ công trên n8n

**Cần chuẩn bị:** máy phải đang bật, đã đăng nhập Windows, **màn hình không khoá** —
vì NeuroForge lái trình duyệt thật bằng Playwright.

---

### Giai đoạn 3 — Nối phần mềm GUI đầu tiên (Illustrator)  ✅ CƠ BẢN XONG

JSX template đã được viết cố định (không còn gọi AI sinh code):
1. ✅ Đọc đường dẫn từ `nf_images_dir.json` — **không viết cứng**
2. ✅ **Không có hộp thoại** khi có file JSON — chỉ fallback dialog khi thiếu JSON
3. ⚠️ Chưa ghi `_done.json` — cần thêm cho forge-kit biết Illustrator đã xong

**Còn cần làm:**
- Thêm bước ghi `_done.json` vào cuối JSX template
- Test chạy thật Illustrator tự động (chưa test end-to-end)

---

### Giai đoạn 4 — Kênh giao hàng sang máy khác  ⬅ đang ở đây

Repo GitHub đã tạo: https://github.com/Selorson/Forge-Kit.git

Hai kênh phân phối:
- NeuroForge — tag + CI + updater. Chậm, có ký số, cho phần lõi
- forge-kit — `git pull`. Tức thì, cho adapter và workflow n8n

`config.json` và `jobs/` đã có sẵn `.gitignore` nên token không lọt lên git.

**Mốc nghiệm thu:** một máy khác `git clone` rồi chạy `kiem-tra.ps1` ra kết quả đúng.

---

### Giai đoạn 5 — Môi trường cho các repo AI

Làm dần, không chặn giai đoạn nào.

**Bắt buộc mỗi repo một môi trường riêng.** Chúng đòi các phiên bản PyTorch xung khắc
nhau, nhét chung một venv là hỏng chắc.

Thứ tự nên làm, dễ trước khó sau:
1. `ffmpeg` — chỉ là tải về, đặt vào PATH
2. `TripoSR` — CPU chạy được, chậm nhưng thấy kết quả
3. `Practical-RIFE` — cân nhắc bản `rife-ncnn-vulkan` thay vì PyTorch, chạy được ngay
4. `Resemble-Enhance` — hoặc thay bằng DeepFilterNet nhẹ hơn
5. `Real-ESRGAN` bản Python — chỉ đáng làm khi đã có 4080
6. `InstantMesh` — **để cuối**, cần ~16GB VRAM, máy hiện tại không chạy nổi

Với mỗi repo: ghim phiên bản thư viện, ghi lại danh sách model weights cần tải. Làm đúng
một lần thì sang máy 4080 chỉ việc lặp lại.

**Mốc nghiệm thu:** `kiem-tra.ps1` báo thêm công cụ chuyển từ "chưa cài" sang "sẵn sàng".

---

### Giai đoạn 6 — Chuyển sang máy RTX 4080

Chỉ làm khi giai đoạn 1–4 đã chạy ổn định trên máy hiện tại.

Thứ tự mang sang:
1. Cài NeuroForge từ file `.exe`, khôi phục dữ liệu
2. `npm install -g n8n@2.26.0`, chép thư mục `.n8n`
3. `git clone` forge-kit, tạo `config.json` với đường dẫn của máy mới
4. Clone 6 repo, dựng môi trường theo ghi chép ở giai đoạn 5
5. Cài Illustrator, Blender, ffmpeg
6. Chạy `kiem-tra.ps1`

**Lưu ý về phần cứng:** 4080 bản laptop chỉ 12GB VRAM, bản desktop và Super mới 16GB.
InstantMesh một mình đã ăn gần hết 16GB — chuyện này ảnh hưởng trực tiếp lúc mua.

**Máy này giữ vai gì sau đó:** vẫn là **máy phát triển** — nơi có mã nguồn NeuroForge,
nơi build và tag. Máy 4080 chỉ nhận bản đã build.

---

## Phần 4 — Những gì bạn cần chuẩn bị

### Ngay bây giờ, không tốn tiền

- **Ổ cứng trống**: model weights của 6 repo tổng cỡ vài chục GB
- **Quyết định về máy 4080**: nâng cấp máy này hay mua máy riêng. Nếu máy riêng, nhớ
  chọn bản **desktop hoặc Super (16GB)**, đừng bản laptop 12GB
- **Chỗ lưu token và mật khẩu**: lần này đã phải reset mật khẩu n8n rồi
- **Tài khoản GitHub** cho repo forge-kit — có thể để private

### Khi cần mua phần mềm — cân nhắc theo khả năng tự động hoá

Tôi đã tra kỹ, mức độ "chịu chơi" khác nhau rất xa:

| Phần mềm | Tự động hoá | Ghi chú |
|---|---|---|
| **After Effects** | Rất tốt | `aerender` render **ngầm thật**, không cần mở giao diện. Tốt nhất trong nhóm Adobe. Thuê bao tháng |
| **Media Encoder** | Tốt | Chạy ngầm, đi kèm gói Adobe |
| **Reaper** | Tốt | $60 mua đứt, có lệnh render dòng lệnh. **DAW duy nhất tự động hoá được đàng hoàng** |
| **DaVinci Resolve** | Trung bình | API Python tốt, nhưng **render ngầm chỉ có ở bản Studio $295**. Bản free bắt buộc mở giao diện |
| **Premiere** | Trung bình | Phải mở giao diện, như Illustrator |
| **FL Studio** | **Không** | Không có lệnh render, không có chế độ chạy nền. Nếu mua với kỳ vọng nối vào dây chuyền thì sẽ hụt |

**Có thể bạn không cần DAW nào cả** cho phần tự động. Thư viện `pedalboard` nạp thẳng VST3
(FabFilter, iZotope, oeksound) trong Python, chạy ngầm 100% — đó là `audio-vst` trong
`tools.json`. DAW chỉ cần khi bạn ngồi sáng tác bằng tay.

### Về vận hành

- **Máy chạy dây chuyền phải mở khoá màn hình.** Không phải vì repo nào, mà vì NeuroForge
  lái trình duyệt thật bằng Playwright — phiên bị khoá là pilot chết. Illustrator cũng dùng
  chung điều kiện đó nên không đòi hỏi gì thêm
- **Không bật tunnel Cloudflare trước khi đặt `api_token`**
- **Mỗi lần đổi tunnel là URL mới** — bot Telegram phải cập nhật theo

---

## Phần 5 — Việc kế tiếp

1. **Push forge-kit lên GitHub** — hoàn tất giai đoạn 4
2. **Thêm `_done.json` vào JSX template** — hoàn tất giai đoạn 3
3. **Nối Telegram trigger** vào n8n workflow — hoàn tất giai đoạn 2
4. Cài ffmpeg + dựng môi trường Python — bắt đầu giai đoạn 5
