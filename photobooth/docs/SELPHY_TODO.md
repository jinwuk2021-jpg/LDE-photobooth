# Kết nối Canon SELPHY CP1500: việc cần làm

Mục tiêu: iPad in thẳng sang SELPHY qua AirPrint, không hiện hộp thoại, đúng khổ postcard 100×148 mm.
Trong app, phần in đã **bật sẵn**: chỉ cần chọn máy in là in được. Mọi tuỳ chọn in đều chỉnh trong admin,
không cần build lại app.

## 0. Mang theo

- [ ] SELPHY CP1500 + dây nguồn
- [ ] Bộ giấy và mực **cỡ Postcard** (KP-108IN: 108 tờ + 3 hộp mực, mỗi hộp mực đủ 36 tờ)
- [ ] Khay giấy cỡ Postcard (khay đi kèm máy)
- [ ] iPad đã cài bản app mới nhất (Claude cài khi iPad cắm cáp vào Mac)
- [ ] Bộ phát Wi‑Fi xách tay (travel router) + nguồn/sạc dự phòng cho nó, và nguồn internet cho nó (SIM 4G, Wi‑Fi
  của địa điểm, hoặc cáp mạng). Không có bộ phát thì dùng hotspot iPhone (mục 1b), kém ổn định hơn.

## 1. Đưa SELPHY vào chung mạng với iPad (bộ phát Wi‑Fi xách tay)

Vì sao dùng bộ phát riêng: hotspot iPhone hay ngắt khi iPhone khoá màn hình, và dò máy in theo tên (Bonjour)
qua hotspot rất chập chờn. Bộ phát riêng + **IP cố định cho SELPHY** + app in thẳng theo IP thì không phải dò tên nữa.

- [ ] Bộ phát: cắm nguồn, bật **sóng 2.4 GHz** (SELPHY chỉ bắt 2.4 GHz). Đặt tên Wi‑Fi và mật khẩu dễ gõ.
  Nếu bộ phát có 2 sóng chung một tên (band steering / smart connect), tách thành 2 tên hoặc tắt 5 GHz.
- [ ] Bộ phát: cho nó internet (SIM 4G, chế độ repeater bắt Wi‑Fi địa điểm, hoặc cắm cáp mạng) để iPad upload được ảnh
- [ ] SELPHY: Menu → Cài đặt Wi‑Fi → Kết nối Wi‑Fi → chọn Wi‑Fi của bộ phát → nhập mật khẩu
  (**không** dùng chế độ "Kết nối trực tiếp", vì iPad sẽ mất internet và không upload được)
- [ ] SELPHY: Cài đặt → Cài đặt máy in → **Tiết kiệm điện (Power Saving): Tắt**. Mặc định máy tự tắt sau ~5 phút
  không dùng, đây là lý do hay gặp nhất khiến app "mất" máy in giữa sự kiện. (Tên mục có thể khác chút tuỳ ngôn ngữ máy.)
- [ ] Cắm SELPHY vào nguồn điện, không chạy pin
- [ ] **IP cố định cho SELPHY**: vào trang quản lý bộ phát (thường in ở mặt dưới máy, ví dụ `192.168.8.1` hoặc
  `192.168.0.1`) → mục Clients / DHCP / LAN → tìm máy tên Canon/SELPHY → **Reserve / Gán IP cố định**
  (DHCP reservation, Address reservation, Static lease: tuỳ hãng gọi). Ghi IP đó lại: ____________
  Không làm bước này thì IP có thể đổi sau khi tắt/bật, lúc đó vào app bấm **Quét mạng tìm máy in** là xong.
- [ ] iPad vào cùng Wi‑Fi đó. Nếu iPad còn nhớ hotspot iPhone thì tắt "Tự động kết nối" với hotspot để iPad khỏi nhảy mạng.
- [ ] Thử ngoài app trước: mở app Ảnh trên iPad → chọn 1 ảnh → Chia sẻ → In → xem SELPHY có hiện trong danh sách và in được không
  - Không thấy máy in: tắt/bật lại SELPHY, kiểm tra SELPHY và iPad cùng một Wi‑Fi

### 1b. Không có bộ phát: hotspot iPhone

- [ ] iPhone: Cài đặt → Điểm truy cập cá nhân → bật **Tối đa hoá tương thích** (để phát sóng 2.4 GHz)
- [ ] SELPHY và iPad vào hotspot đó; Tiết kiệm điện của SELPHY tắt như trên
- [ ] iPhone cắm sạc, để màn hình sáng hoặc ở trang Điểm truy cập cá nhân (hotspot ít bị ngắt hơn)

## 2. Cài đặt trong app

Mở admin: giữ nút bánh răng ⚙ ở góc trên bên phải màn chờ 3 giây (vòng vàng chạy đầy).

- [ ] Trang **Máy in** → thẻ **Khi in**: **Tự in khi khách bấm In** đang bật (bật sẵn)
- [ ] Thẻ **Kết nối thủ công bằng IP** (nên dùng, ổn định nhất): nhập IP cố định của SELPHY → **Kết nối**,
  hoặc bấm **Quét mạng tìm máy in** → chọn Canon SELPHY CP1500 trong danh sách.
  App hỏi máy in trước khi lưu: IP sai hoặc máy in không trả lời thì **không** lưu và báo lỗi.
  Tên máy in hiện thành "Canon SELPHY CP1500 · <IP>". (Nếu iPad hỏi quyền "Mạng cục bộ" thì bấm **Cho phép**.)
- [ ] Cách cũ, dùng khi không có bộ phát: **Tìm máy in AirPrint** → chọn SELPHY (dò theo tên, kém ổn định hơn)
- [ ] Góc trên bên phải trang hiện nhãn xanh **Sẵn sàng**; thẻ **Kiểm tra nhanh**: **Máy in phản hồi** có số ms
- [ ] Thanh bên trái: chấm xanh cạnh **Máy in**

App tự giữ kết nối: hỏi máy in mỗi 15 giây khi không thấy (mỗi 60 giây khi đang ổn), và hỏi lại ngay khi mở
lại app (chỉ để biết máy in còn đó, **không** tự gửi lại gì).

Khi lưu máy in theo IP, app còn đọc được trạng thái của máy: **hết giấy, hết mực, kẹt giấy, nắp mở** hiện ngay
trên nhãn trạng thái ở trang Máy in (đỏ). Lúc đó app **không gửi** tấm nào, các tấm giữ ở **Chờ in**; thêm giấy /
thay hộp mực xong là app tự in tiếp (chưa có gì được gửi nên không lo in trùng). Tấm chờ quá 15 phút thì thôi, bấm
**In lại** nếu vẫn cần. "Sắp hết mực/giấy" chỉ hiện để biết, vẫn in bình thường.

Hàng đợi in: in lần lượt từng tấm theo thứ tự bấm. Tấm nào lỗi (máy in tắt / mất kết nối, hết giấy, kẹt giấy,
không phản hồi sau 3 phút) thì **dừng ở đó, chỉ báo Lỗi** kèm lý do trong **Lịch sử in**; các tấm sau vẫn in bình
thường. App **không bao giờ tự in lại**. Kiểm tra khay giấy, tấm nào chưa ra thật thì bấm **In lại** (hoặc
**Thử lại lỗi** cho tất cả).

Tốc độ: **Máy in → Gửi in nhanh** (bật sẵn, cho khổ Postcard) gửi thẳng file ảnh sang máy in thay vì để iPad
dựng lại cả trang, nên SELPHY nhận dữ liệu nhanh hơn. Lịch sử in ghi số giây gửi của mỗi lượt ("Đã in ×1 · 12s").
Nếu bản in bị lệch hay có viền lạ khi bật, tắt nó đi và báo lại.

## 3. In thử từng khung (ghi lại kết quả)

Trang **Máy in** → **In thử** → chọn khung, hoặc trang **Khung ảnh** → nút máy in trên từng thẻ khung đang bật (mặc định 2 Cut Ngà, 3 Cut Ngà, 4 Cut Đen, 6 Cut Ngà).

| Kiểm tra | 2 Cut | 3 Cut | 4 Cut | 6 Cut |
|---|---|---|---|---|
| In ra mà **không** hiện hộp thoại nào trên iPad | | | | |
| Đúng khổ postcard, không bị thu nhỏ hay chừa lề trắng lạ | | | | |
| In tràn lề, không có viền trắng quanh ảnh | | | | |
| Mép bị cắt bao nhiêu (đường khung mảnh sát mép bị cắt cũng không sao) | | | | |
| QR và chữ còn nguyên, không bị cắt | | | | |
| **4 Cut** nằm đúng chiều, không bị xoay 2 lần | – | – | | – |
| Màu vàng in ra có đẹp không (in nhiệt hay ra tối) | | | | |
| Dùng điện thoại quét QR trên tấm in → mở được trang | | | | |

Tấm in thử có QR trỏ tới một link giả (`.../b/testtesttest`): trang sẽ báo "đang tải lên", như vậy là bình thường.

## 3b. Tự chỉnh nếu bản in chưa đẹp (trang Máy in, rồi In thử lại)

| Thấy gì | Chỉnh |
|---|---|
| Có viền trắng quanh ảnh (khổ Postcard) | tắt **Gửi in nhanh** rồi in thử lại; vẫn còn thì báo lại |
| In ra bị phóng to, mất mép / bị xoay | **Máy in → Khi in → Khổ giấy** chọn đúng giấy đang lắp (SELPHY: Postcard; máy in ảnh: 2L hoặc L) |
| Màu in ra nhạt, thiếu đậm | thẻ **Màu tấm in** → **Độ đậm màu: Rất đậm** (mặc định là Đậm) |
| Màu quá gắt, da bị đỏ / cam | **Độ đậm màu: Vừa** |
| Ảnh in ra tối, màu vàng bị xỉn | **Độ sáng: +5%**, chưa đủ thì **+10%** |
| Ảnh nhạt, bị bạc / mờ như phủ sương | **Độ sáng: −5%** (và kiểm tra Độ đậm màu) |
| Tấm 4 Cut lộn đầu | bật **Xoay 4 Cut theo chiều ngược lại** |

Các tuỳ chọn này áp dụng cho mọi lần in sau, kể cả In lại. Ảnh gửi lên web không bị ảnh hưởng.

## 4. Thử hàng đợi và lỗi

- [ ] Bấm In thử 3 lần liên tiếp thật nhanh → máy in ra đủ 3 tấm lần lượt, không mất tấm nào
- [ ] Đo thời gian in một tấm (CP1500 khoảng 40–45 giây mỗi tấm postcard)
- [ ] **Tắt SELPHY** rồi bấm In thử → nhãn **Mất kết nối**, lệnh nằm chờ (trang **Lịch sử in**: Chờ máy in) → bật máy lại → tự in
- [ ] **Rút khay giấy** (giả hết giấy) rồi bấm In thử → ghi lại chuyện gì xảy ra:
  - báo Lỗi ngay, hay
  - đứng chờ (app tự bỏ qua sau tối đa **3 phút** rồi báo "Máy in không phản hồi sau 3 phút")
- [ ] Lắp lại giấy → **Lịch sử in** → **Thử lại lỗi**

## 5. Chạy thử một lượt thật

- [ ] Màn chờ → chọn khung → chụp → chọn ảnh → **In** → màn "Đang in!" hiện QR
- [ ] Máy in ra đúng tấm đó, QR trên giấy mở đúng trang ảnh và video
- [ ] Góc màn chờ hiện "máy in ok"

## 6. Gửi lại cho Claude

- Ảnh chụp các tấm in thử (thấy rõ mép, viền, màu, QR)
- Bảng ở mục 3 đã điền
- Ảnh chụp màn hình trang **Máy in** và **Lịch sử in** nếu có lỗi
- Thời gian in một tấm, và kết quả thử rút khay giấy

Nếu chỉnh ở mục 3b vẫn chưa ổn, Claude có thể chỉnh thêm:
- lề an toàn hoặc tỉ lệ tấm in nếu bị cắt mép hay có viền trắng
- chiều xoay của 4 Cut
- độ sáng và màu vàng nếu in ra tối
- thời gian chờ lỗi hoặc cách báo lỗi cho nhân viên

## Ghi chú kỹ thuật

- App gửi lệnh in qua `UIPrintInteractionController` tới máy in đã chọn (`UIPrinter(url:)`), loại ảnh `.photo`, khổ dọc,
  khổ giấy 283.5 × 419.5 pt (100×148 mm). Luôn in tràn lề (không còn tuỳ chọn "Có viền"): giấy
  cùng tỉ lệ tấm in (Postcard) thì tấm in phủ kín tờ giấy, khổ khác (2L, L) thì nằm trọn trong vùng in, không bị cắt. Lệnh in đi lần lượt từng cái: lệnh sau chỉ gửi khi lệnh trước đã báo xong
  hoặc đã quá 3 phút.
- File gửi máy in: `Booth/<ngày>/<giờ>/print.jpg` (4 Cut dùng `print_may_in.jpg`, đã xoay dọc). In thử nằm trong `Booth/in-thu/`.
- Code: `ios/Runner/AppDelegate.swift` (phần native), `lib/services/printer.dart` (hàng đợi in).
