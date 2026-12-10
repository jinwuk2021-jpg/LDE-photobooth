# Photobooth

App photobooth cho một sự kiện, chạy trên iPad Pro 11" (M4), xoay ngang, in ra Canon SELPHY CP1500.
Dùng lại từ Lensly: camera và clip Live (`packages/film_camera`, live recorder, ring buffer), chuỗi chụp tự động,
6 filter, làm mịn da, bảng màu và font, cùng máy chủ chia sẻ (Worker `lenslycam.com`, trang `/b/<id>`).

Ảnh chụp bằng camera trước của iPad, hoặc bằng máy ảnh Sony a6300 cắm cáp USB (docs/SONY_A6300_TODO.md).

Luồng: màn chờ → chọn khung (các khung đang bật trong admin) → chụp (số ô + 2 tấm: 2 Cut chụp 4, 3 Cut chụp 5, 4 Cut chụp 6, 6 Cut chụp 8) → chọn ảnh và filter trong thời gian giới hạn (mặc định 45 giây, chỉnh trong admin; hết giờ tự chọn đủ và in) → In → màn cảm ơn có QR. QR chỉ được tạo khi bấm In và in ở vị trí cố định của từng khung. 4 Cut là khổ ngang, khi in được xoay sẵn cho vừa giấy dọc.

## Build (chỉ cài lên iPad của mình, không lên App Store)

Chuẩn bị một lần:

1. Trong repo Lensly, deploy Worker có phần booth (xem `server/share-worker/README.md`, mục "Photobooth sự kiện"):
   ```sh
   cd ~/Vintage-Came/server/share-worker
   npx wrangler secret put BOOTH_KEY     # chuỗi ngẫu nhiên: openssl rand -hex 24
   npx wrangler deploy
   ```
   Trên Cloudflare, bucket `fct-clips` → Lifecycle rules → thêm prefix `booth/` → xoá sau 30 ngày.
2. `cp booth_defines.example.json booth_defines.json` rồi dán `BOOTH_KEY` vào file đó (file này không đưa lên git).
3. Mở `ios/Runner.xcworkspace` bằng Xcode → Runner → Signing & Capabilities → chọn Team (Apple ID cá nhân cũng được).

Cài lên iPad (cắm cáp, bật Developer Mode trên iPad):

```sh
flutter pub get
flutter run --release --dart-define-from-file=booth_defines.json
```

Nếu dùng Apple ID miễn phí, app hết hạn sau 7 ngày. Nhớ cài lại sát ngày sự kiện.

Ảnh của mỗi lượt khách nằm trong app Tệp → Trên iPad → Photobooth → `Booth/<ngày>/<giờ>/`
(`print.jpg`, `1–4.jpg`, `1–4.mp4`, `link.txt`), nên không mất ảnh khi upload lỗi.

Màn admin: giữ nút bánh răng ⚙ ở góc trên bên phải màn chờ 3 giây (vòng vàng chạy đầy thì mở; chạm nhẹ chỉ hiện lời nhắc; không có PIN).

Khung in: 8 khung có sẵn (2 / 3 / 4 / 6 Cut, mỗi loại nền ngà và nền đen). Vị trí ô ảnh và QR nằm trong
`assets/frames/<id>/frame.json` (lấy từ gói thiết kế); phần trang trí, tiêu đề, dòng ngày và dòng "Quét mã…" vẽ bằng code
nên luôn theo nội dung nhập trong admin và ngôn ngữ khách chọn. Mặc định bật 2 Cut ngà, 3 Cut ngà, 4 Cut đen, 6 Cut ngà;
bật / tắt trong admin → **Khung ảnh** (luôn còn ít nhất 1 khung).

## Checklist trước sự kiện

1. Bật bộ phát Wi‑Fi xách tay (sóng 2.4 GHz). SELPHY và iPad cùng vào mạng đó, SELPHY có IP cố định
   (không có bộ phát thì dùng hotspot iPhone, bật **Tối đa hoá tương thích**).
2. Máy ảnh Sony a6300 (nếu dùng): cắm cáp, làm theo [docs/SONY_A6300_TODO.md](docs/SONY_A6300_TODO.md).
   Không cắm máy ảnh thì app tự chụp bằng camera iPad.
3. Mở admin → **Máy in** → nhập IP của SELPHY (hoặc **Quét mạng tìm máy in**) → **In thử** từng khung. Làm theo [docs/SELPHY_TODO.md](docs/SELPHY_TODO.md).
4. Chụp thử một lượt. Quét QR bằng điện thoại có cài Lensly và một điện thoại không cài: phải xem được ảnh in, 4 ảnh,
   4 clip, và tải về được. Ở góc màn chờ phải hiện "đã lên hết".
5. Vào admin sửa **tiêu đề** và **dòng ngày**. Chọn mức **làm mịn da**.
6. Bật **Guided Access**: Cài đặt → Trợ năng → Truy cập được hướng dẫn. Mở app, bấm nút sườn 3 lần để bắt đầu.
7. Cắm sạc cho iPad. Màn hình không tự khoá khi app đang mở.

## Chạy test

```sh
flutter test                                             # app
cd ~/Vintage-Came/server/share-worker && npm test        # Worker
```

Test trên iPad thật (camera, Live clip, filter trên GPU, ghép 8 khung, upload lên Worker, hàng đợi in khi máy in tắt).
Qua Wi‑Fi `flutter test` không kết nối được, nên build bản chạy test rồi đọc log trong app:

```sh
flutter build ios --release -t integration_test/device_test.dart --dart-define-from-file=booth_defines.json
xcrun devicectl device install app --device <iPad> build/ios/iphoneos/Runner.app
xcrun devicectl device process launch --device <iPad> --terminate-existing com.lde.photobooth
# ~2 phút sau, khi log có dòng DONE:
xcrun devicectl device copy from --device <iPad> --domain-type appDataContainer \
  --domain-identifier com.lde.photobooth --source Documents/device_test.log --destination .
```

Xong nhớ cài lại app thật (`flutter build ios --release --dart-define-from-file=booth_defines.json` rồi `install` như trên).
