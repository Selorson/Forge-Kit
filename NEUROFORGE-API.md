# Bốn địa chỉ điều khiển lần chạy — ĐÃ LÀM XONG

Trạng thái: **code đã viết, `cargo check` và `svelte-check` đều sạch. Chưa chạy thử thật.**
Cần build và tag mới dùng được (`RELEASE_GUIDE.md`), rồi đặt `minVersion` trong
`config.json` cho khớp.

---

## Phát hiện quan trọng khi bắt tay vào làm

Kế hoạch ban đầu ghi "chỉ sửa `api_server.rs`". **Không đủ.**

Engine workflow của NeuroForge chạy ở **frontend** (`lib/pipeline/steps.ts` +
`stores/commandCenter.svelte.ts`), không phải ở Rust. Rust chỉ lưu đồ thị workflow dưới
dạng chuỗi JSON. Nên một endpoint HTTP trong Rust **không thể tự chạy workflow** — nó
phải nhờ frontend.

Cách giải: Rust làm **hộp thư**, frontend làm **thợ**.

```
n8n → POST /api/run → Rust ghi vào sổ, phát sự kiện "api://run-request"
                              ↓
                    frontend bắt sự kiện, thả vào hàng đợi commandCenter
                              ↓
                    frontend gọi ngược lệnh api_run_report mỗi 2 giây
                              ↓
n8n → GET /api/run/{id} → Rust đọc sổ trả lời
```

Điểm đáng giá: cầu nối dùng **đúng hàng đợi mà Telegram và lịch trình đang dùng**, không
mở đường chạy riêng. Nhờ vậy hai khoá `browserLock` / `renderLock` sẵn có tự động áp
dụng — n8n không thể vô tình khiến hai lần chạy tranh nhau trình duyệt.

---

## Các file đã sửa

| File | Sửa gì |
|---|---|
| `src-tauri/src/api_server.rs` | 4 địa chỉ + `ApiRun` / `ApiRunState` + lệnh `api_run_report` + kiểm tra token |
| `src-tauri/src/lib.rs` | Đăng ký `ApiRunState` và lệnh `api_run_report` |
| `src/lib/pipeline/apiBridge.ts` | **File mới** — cầu nối phía frontend |
| `src/routes/+page.svelte` | Gọi `startApiBridge()` lúc khởi động |
| `src/lib/stores/commandCenter.svelte.ts` | `enqueueLine` trả về id lần chạy (thêm 1 dòng) |

Không đụng `Cargo.toml` — `uuid` đã có sẵn, nên **không kích hoạt build lại cache CI**.

---

## Bốn địa chỉ

### `POST /api/run`

```json
{
  "workflowId": 3,
  "jobDir": "D:/.../forge-kit/jobs/20260806-143000-character-board",
  "outDir": "D:/.../steps/neuroforge-3",
  "params": { "channel": "selorson" }
}
```
→ `{ "success": true, "runId": "run_a1b2c3..." }`

Nhận `workflowId` chứ không phải tên công việc. Thêm quy trình mới về sau chỉ là **tạo
workflow trong giao diện NeuroForge** — là dữ liệu, không phải mã — rồi bảo n8n gọi số
khác. Không phải build lại `.exe` lần nào nữa.

Chấp nhận `workflowId` cả dạng số lẫn chuỗi cho tiện phía n8n. Workflow không tồn tại
thì trả 404 ngay, không xếp hàng.

**`params` — truyền đầu vào cho lần chạy.** Đây là thứ cho phép nói *"chạy workflow 5
**với đầu vào này, cho kênh kia**"* thay vì chỉ *"chạy workflow 5"* với đầu vào cứng nằm
sẵn trong đồ thị. Tất cả đều tuỳ chọn:

```json
{
  "workflowId": 5,
  "params": {
    "seedInputFiles": { "node-abc": { "prompts": [ ... ] } },
    "resumeOutputs":  { "node-xyz": { ... } },
    "channelId": 2, "channelName": "Selorson", "channelLang": "vi",
    "articleTitle": "...", "contentItemId": 12, "scheduleSlotId": 7
  }
}
```

- `seedInputFiles` — nạp thẳng giá trị vào cổng của node, engine đọc khi cổng đó **không
  có dây nối tới**. Đây là cách đặt đầu vào **bằng dữ liệu**, không phải bằng cách tiêm
  JavaScript vào giao diện.
- `resumeOutputs` — chạy tiếp từ đầu ra đã lưu, bỏ qua các node phía trên.

Cầu nối lọc kiểu trước khi đưa vào engine: sai kiểu thì bỏ qua chứ không truyền bừa, vì
engine nhận giá trị lạ sẽ hỏng ở chỗ rất khó lần ra.

**`params.nodeConfig` — đổi file nguồn mỗi lần chạy.** Đây là thứ quyết định workflow có
tự động hoá được hay không.

```json
{
  "workflowId": 5,
  "params": {
    "nodeConfig": {
      "<id node Claude Pilot>": {
        "cpImports": { "md": "D:/.../kich-ban-bai-moi.md" }
      }
    }
  }
}
```

**Vấn đề nó giải quyết.** Node Claude Pilot chạy theo preset đã lưu trong tab Claude Pilot.
Trong preset, mỗi node có các slot nạp file — ví dụ Storyboard có `md` (Kịch bản MD),
`step2`, `checkpoint`. File đó **nằm cứng trong preset**, nên chạy bao nhiêu lần cũng ra
đúng bài cũ.

Và cơ chế bơm input từ ngoài có sẵn **không cứu được**, vì trong `runClaudePilotGraph` có
điều kiện:

```ts
&& !n.imports[si.slot]   // slot đã có file nạp tay → BỎ QUA input từ ngoài
```

`cpImports` là đường ghi đè tường minh, thắng cả file đã lưu. Ghi chú quan trọng:

- Giá trị là **đường dẫn file**, không phải nội dung — vì `CPNode.imports` vốn giữ đường
  dẫn để Playwright tải file lên claude.ai. (Khác với `seedInputFiles` ở tầng ngoài,
  chỗ đó giữ **nội dung**.)
- **Không ghi đè preset đã lưu.** Preset được `JSON.parse` mới mỗi lần chạy, sửa chỉ có
  tác dụng trong lần chạy đó. Lần sau không truyền thì vẫn dùng file cũ.
- Việc thay file được làm **trước khi tính vân tay đồ thị**. Chi tiết này quan trọng: nếu
  tính vân tay trước, đổi bài mới mà vân tay không đổi thì engine sẽ **resume checkpoint
  của bài cũ** và cho ra đúng bài cũ. Đặt đúng thứ tự thì đổi file là tự động bỏ checkpoint.

`nodeConfig` đặt được **bất kỳ trường config nào** của node, không riêng `cpImports`.

### `GET /api/executions?limit=20&workflow_id=3`

Lịch sử chạy, đọc thẳng bảng `cc_executions`. **Không cần giao diện đang mở** — khác với
`/api/run/{id}` vốn chỉ theo dõi các lần chạy do n8n khởi động trong phiên hiện tại.

Dùng để trả lời *"workflow X chạy lần cuối lúc nào, kết quả ra sao"* — thứ cần thiết trong
một hệ thống lấy code làm chủ đạo, nơi mọi bước phải kiểm chứng được chứ không tin suông.

```json
{ "success": true, "count": 2, "executions": [
  { "id": 412, "workflowId": 3, "workflowName": "...", "source": "api",
    "status": "done", "startedAt": "...", "finishedAt": "...",
    "durationMs": 184320, "summary": "..." } ] }
```

### `GET /api/run/{runId}`

```json
{
  "success": true, "runId": "run_a1b2c3", "workflowId": 3,
  "status": "running", "stage": "cloud",
  "progress": "T6 Storyboard…",
  "outDir": "...", "jobDir": "...", "execId": 412, "error": null
}
```

`status`: `queued` · `running` · `waiting` · `done` · `error` · `cancelled`

`outDir` trả về **thư mục thật mà engine đã ghi** (`outputContext.paths.articleDir`),
không phải thư mục n8n đề nghị. Adapter đọc giá trị này để biết lấy file ở đâu.

**Có chống treo:** giao diện không nhận việc trong 120 giây thì tự chuyển sang `error`
với thông báo *"App đã mở và đã đăng nhập chưa?"*. Không có cái này thì n8n chờ vô tận
khi app đang ở màn hình PIN.

### `POST /api/run/{runId}/cancel`

Gọi `stopLineRun` — đúng đường mà nút dừng trong giao diện đang dùng, nên nó cũng dừng
được Playwright (`pw_stop`) và Video Forge (`vf_cancel`).

### `POST /api/run/{runId}/resume`

Chỉ chấp nhận khi đang `waiting`, ngược lại trả 409.

---

## ⚠️ Giới hạn thật của `waiting` / `resume` — đọc kỹ

Tài liệu bản trước của tôi hứa nhiều hơn thực tế. Nói lại cho đúng:

**Chế độ chạy từng chặng (`runMode: "step"`) hiện KHÔNG hoạt động trong hàng đợi nền.**
Nó chỉ chạy ở engine giao diện (`runWorkflow` trong `AgenticWorkflow.svelte`). Hàng đợi
nền — nơi Telegram, lịch trình, và giờ là n8n cùng dùng — không có điểm dừng từng chặng.

Nên `waiting` hiện **chỉ xảy ra ở một chỗ**: khi engine phát hiện clip hỏng và chờ người
thay (`badClipPause`). Lúc đó `resume` sẽ trả lời "thử lại".

Hệ quả thực tế: **kịch bản đan xen giữ nguyên phiên trình duyệt chưa dùng được.** Muốn
có, phải thêm một hook tạm dừng theo chặng vào `steps.ts` — việc đó lớn hơn hẳn và nên
làm riêng.

Trước mắt cứ dùng cách gọi rời từng lần: `POST /api/run` một workflow, chờ `done`, làm
việc khác, rồi `POST /api/run` workflow tiếp theo. Cách này **chạy được ngay** và vẫn
"quay lại NeuroForge nhiều lần" như bạn muốn — chỉ là mỗi lần nó phải dựng lại phiên
trình duyệt.

---

## Khoá cổng 3030

Trước đây cổng 3030 **không có xác thực nào cả**, trong khi `start_n8n_tunnel.ps1` phơi
n8n ra internet. API có `/api/files/read` và `/api/files/save` (đọc ghi file tuỳ ý) cùng
`/api/auth/users/create`.

Cách vá đã chọn: **có thì kiểm, không có thì thôi.**

- Chưa đặt token → API mở như cũ. **Mọi workflow n8n hiện tại vẫn chạy bình thường**,
  không có gì gãy khi cập nhật.
- Đặt token → mọi địa chỉ (trừ `/api/health`) đòi header `X-Forge-Token`.

Chọn cách này vì bật khoá cứng ngay sẽ làm hỏng toàn bộ workflow cũ và cả bot Telegram
đang chạy trong n8n.

**Cách bật:** mở NeuroForge → **Quản lý Database** → bảng `app_config` → thêm một dòng:

| key | value |
|---|---|
| `api_token` | một chuỗi ngẫu nhiên dài |

Rồi đặt đúng chuỗi đó vào `neuroforge.token` trong `forge-kit/config.json`.

Nhớ bật **trước khi** mở tunnel Cloudflare lần kế tiếp.

---

## Hai thứ CỐ Ý không làm

**Không thêm endpoint quản lý lịch chạy.** NeuroForge đã có scheduler riêng, n8n cũng có
Schedule Trigger. Mở API cho cái thứ nhất là có **hai bộ lịch cùng tồn tại** — rồi sẽ đến
lúc chúng chạy chồng nhau hoặc mâu thuẫn, mà lúc đó không biết mở cái nào ra sửa.

Ranh giới nên giữ: **n8n nắm lịch cho mọi dây chuyền xuyên ứng dụng**, scheduler trong
NeuroForge chỉ lo việc nội bộ của NeuroForge. Một nguồn sự thật cho mỗi loại việc.

**Không thêm API cấp cao cho Claude Pilot.** Nhu cầu "đặt đầu vào trước khi chạy" đã được
`params.seedInputFiles` giải quyết, và giải quyết theo cách **đúng tinh thần code chủ đạo
hơn**: đặt giá trị vào cổng của node bằng dữ liệu, thay vì tiêm JavaScript thao tác DOM của
claude.ai qua `/api/ui/claude_chat/eval` — thứ sẽ vỡ mỗi lần Claude đổi giao diện.

Nếu sau này vẫn cần thao tác ở tầng thấp thì `eval` vẫn còn đó, nhưng nó nên là lối thoát
hiểm, không phải đường chính.

## Còn phải làm

1. **Chạy thử.** Chưa test thật — cần đóng NeuroForge đang chạy (nó giữ cổng 3030) rồi
   `npm run tauri dev`.
2. **Build và tag** theo `RELEASE_GUIDE.md`. Nhớ: không sửa version thủ công, CI lấy từ tag.
3. **Đặt `minVersion`** trong `forge-kit/config.json` bằng đúng số tag vừa đẩy.
