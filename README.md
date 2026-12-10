# SussyNotch

Bản tùy chỉnh cá nhân của [Boring Notch](https://github.com/TheBoredTeam/boring.notch), dựa trên giao diện [2.8-rc.2](https://github.com/TheBoredTeam/boring.notch/releases/tag/v2.8-rc.2).

## Thay đổi riêng trong SussyNotch

| Tính năng | Thay đổi |
| --- | --- |
| Kích thước notch | Chỉnh chiều rộng notch thu gọn từ 185 đến 360 pt và chiều cao tùy chỉnh đến 80 pt. Chiều cao tùy chỉnh có hiệu lực cả khi notch trên màn hình rời đang ở trạng thái chờ. |
| Mission Control | Notch trên màn hình rời trượt lên khi mở Mission Control và trượt xuống khi đóng. Có thể đổi tốc độ hoặc chọn ẩn/hiện tức thì. Hiệu ứng mở rộng khi rê chuột được xử lý riêng. |
| HUD hệ thống | Tùy chỉnh thời gian hiện HUD và bước tăng giảm của nguồn tích hợp. Đã sửa luồng kiểm tra quyền để kiểm tra đúng tiến trình bắt phím media của app. |
| Điều khiển màn hình rời | Chỉnh riêng độ sáng kết hợp, độ sáng phần cứng, độ sáng phần mềm và độ tương phản phần cứng cho từng màn hình có hỗ trợ. Các thanh chỉnh dùng [API tích hợp của BetterDisplay](https://github.com/waydabber/BetterDisplay/wiki/Integration-features,-CLI), nên BetterDisplay cần chạy nền. |
| Phản hồi khi chỉnh HUD | Làm mượt cập nhật giá trị, gom các lần kéo thanh trượt trước khi gửi lệnh và chuyển HUD về màn hình đang có notch khi màn hình đích không có notch. |
| Cập nhật và báo lỗi | Bản fork cập nhật bằng cách build lại từ repo này. Liên kết GitHub và báo lỗi trong app trỏ về SussyNotch. |

Đã kiểm tra HUD âm lượng và độ sáng, hiệu ứng Mission Control và khả năng đọc/ghi độ sáng trên màn hình MSI MD342CQP và LG UltraFine trong quá trình phát triển.

## Cài đặt khi sử dụng

- **Settings → Notch → Sizing** để chỉnh chiều rộng. Chọn **Custom height** cho loại màn hình tương ứng để chỉnh chiều cao.
- **Settings → Notch → Window** để chỉnh hành vi và tốc độ khi mở hoặc đóng Mission Control.
- **Settings → OSD** để bật **Replace System OSD**, chọn nguồn điều khiển và chỉnh thời gian hiện HUD.
- **Settings → OSD → External displays** để chọn màn hình và chỉnh độ sáng, độ tương phản. Chọn **BetterDisplay** làm **Brightness Source** nếu dùng phím độ sáng của BetterDisplay để hiện HUD ở notch.

Để bắt phím media, cấp quyền cho **đúng ứng dụng đang chạy** trong **System Settings → Privacy & Security → Accessibility** (tên trên macOS 27.2 là **Device Control and Data Access**). Sau khi build lại bản ký cục bộ, nếu công tắc vẫn bật mà app báo thiếu quyền, gỡ mục cũ, thêm lại đúng tệp `.app` đang dùng rồi mở lại app. [Hướng dẫn cấp quyền của Apple](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).

## Build từ mã nguồn

Cần macOS 15.6 trở lên và Xcode 26 trở lên. Bản tùy chỉnh được kiểm tra với Xcode 27.2.

```bash
git clone https://github.com/VuxSussy/sussynotch.git
cd sussynotch
open boringNotch.xcodeproj
```

Chọn scheme `boringNotch` và bấm **Run** trong Xcode. Nếu build chạy ngoài Xcode, dùng danh tính ký phát triển phù hợp cho app và thư viện đi kèm.

Để chạy bộ kiểm thử:

```bash
xcodebuild -project boringNotch.xcodeproj -scheme boringNotch \
  -configuration Debug -destination 'platform=macOS' test
```

## Nguồn gốc và giấy phép

Cảm ơn [TheBoredTeam](https://github.com/TheBoredTeam/boring.notch) và các tác giả của [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter) và [NotchDrop](https://github.com/Lakr2003/NotchDrop). Icon gốc của [@maxtron95](https://github.com/maxtron95). Xem [GPL-3.0](LICENSE) và [giấy phép của các thành phần bên thứ ba](THIRD_PARTY_LICENSES).
