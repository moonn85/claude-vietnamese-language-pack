# Gói tiếng Việt cho Claude Desktop

Gói này thêm locale `vi-VN` cho Claude Desktop trên Windows và macOS, kèm bộ tài nguyên giao diện đã dịch sang tiếng Việt.

> Claude Desktop là sản phẩm của Anthropic. Dự án này chỉ phục vụ mục đích học tập/cá nhân và không liên quan đến Anthropic.

## Yêu Cầu

- Đã cài [Claude Desktop](https://claude.ai/download)
- Windows 10/11 hoặc macOS
- macOS cần Python 3 hệ thống (`/usr/bin/python3`) và các công cụ mặc định như `codesign`, `xattr`, `osascript`
- Nếu dùng Cowork/3P mode, bạn cần endpoint API riêng theo hướng dẫn của Claude Desktop

## Cài Nhanh

### Windows

1. Tải repo bằng Git hoặc file ZIP rồi giải nén.
2. Thoát hoàn toàn Claude Desktop.
3. Chạy `Cai dat goi tieng Viet.bat`.
4. Chấp nhận hộp thoại quyền Administrator.
5. Đợi script cài xong và khởi động lại Claude.
6. Nếu Claude chưa tự chuyển ngôn ngữ, vào phần cài đặt và chọn tiếng Việt.

### macOS

1. Tải repo bằng Git hoặc file ZIP rồi giải nén.
2. Thoát hoàn toàn Claude Desktop.
3. Chạy `Cai dat goi tieng Viet.command`.
4. Nhập mật khẩu macOS để cho phép sửa `/Applications/Claude.app`.
5. Đợi script sao lưu, vá tài nguyên, ký lại ứng dụng và mở lại Claude.
6. Nếu chưa tự chuyển, vào phần cài đặt của Claude và chọn tiếng Việt.

Nếu macOS không cho chạy file `.command`, cấp quyền thực thi trước:

```bash
chmod +x "./Cai dat goi tieng Viet.command" "./Go goi tieng Viet.command"
```

## Gỡ Cài Đặt

### Windows

1. Thoát hoàn toàn Claude Desktop.
2. Chạy `Go goi tieng Viet.bat`.
3. Chấp nhận quyền Administrator.
4. Đợi script xóa file dịch, gỡ đăng ký `vi-VN` và đặt `locale` về `en-US`.

### macOS

1. Thoát hoàn toàn Claude Desktop.
2. Chạy `Go goi tieng Viet.command`.
3. Nhập mật khẩu macOS.
4. Script khôi phục bản sao lưu đầy đủ gần nhất và đặt `locale` về `en-US`.

Trên macOS, script không vá ngược tại chỗ. Nếu không tìm thấy bản sao lưu, hãy khôi phục hoặc cài lại Claude Desktop chính thức trước rồi chạy gỡ lại.

## Dùng Từ Dòng Lệnh

### Windows PowerShell

```powershell
# Cài đặt, cần quyền Administrator
powershell -ExecutionPolicy Bypass -File .\LanguagePack.ps1

# Gỡ cài đặt, đưa Claude về tiếng Anh
powershell -ExecutionPolicy Bypass -File .\LanguagePack.ps1 -Uninstall

# Không tự khởi động lại Claude sau khi cài/gỡ
powershell -ExecutionPolicy Bypass -File .\LanguagePack.ps1 -NoRestart

# Trích xuất nguyên văn en-US để cập nhật bản dịch
powershell -ExecutionPolicy Bypass -File .\LanguagePack.ps1 -Extract
```

### macOS Python 3

```bash
# Cài đặt
sudo /usr/bin/python3 ./LanguagePack.mac.py --user-home "$HOME" --launch

# Gỡ cài đặt, khôi phục bản sao lưu đầy đủ gần nhất
sudo /usr/bin/python3 ./LanguagePack.mac.py --uninstall --user-home "$HOME" --launch

# Chạy thử trong bản sao tạm, không thay /Applications/Claude.app
sudo /usr/bin/python3 ./LanguagePack.mac.py --app /Applications/Claude.app --user-home "$HOME" --dry-run

# Trích xuất tài nguyên en-US hiện tại và tạo template vi-VN
sudo /usr/bin/python3 ./LanguagePack.mac.py --extract --app /Applications/Claude.app
```

`LanguagePack.mac.py` hỗ trợ các tham số:

- `--uninstall`
- `--extract`
- `--app <path>`
- `--user-home <path>`
- `--dry-run`
- `--launch`

## Cấu Trúc

```text
├── Cai dat goi tieng Viet.bat
├── Go goi tieng Viet.bat
├── Cai dat goi tieng Viet.command
├── Go goi tieng Viet.command
├── LanguagePack.ps1
├── LanguagePack.mac.py
├── tools/translate_to_vi.py
└── translated-vi-VN/
    ├── ion-dist/vi-VN.json
    ├── desktop-shell/vi-VN.json
    ├── statsig/vi-VN.json
    └── macos/Localizable.strings
```

## Nguyên Lý Hoạt Động

### Windows

Script PowerShell thực hiện các bước chính:

1. Tìm thư mục cài đặt Claude Desktop trong WindowsApps.
2. Ghi 3 file JSON tiếng Việt vào tài nguyên Claude:
   - `ion-dist/i18n/vi-VN.json`
   - `vi-VN.json`
   - `ion-dist/i18n/statsig/vi-VN.json`
3. Vá danh sách locale trong bundle JS để thêm `"vi-VN"`.
4. Cập nhật `config.json` của Claude/Claude-3p để đặt `locale` thành `"vi-VN"`.

Khi gỡ, script xóa file dịch, gỡ `"vi-VN"` khỏi bundle JS nếu có thể và đặt `locale` về `"en-US"`.

### macOS

Script Python thực hiện các bước chính:

1. Tìm `/Applications/Claude.app`, có thể ghi đè bằng `--app`.
2. Thoát Claude và sao chép app vào thư mục tạm trước khi sửa.
3. Vá whitelist locale trong các bundle JS dưới `Contents/Resources/ion-dist/assets/v1/` để thêm `vi-VN`.
4. Ghi tài nguyên JSON tiếng Việt; với `ion-dist`, script trộn theo key từ `en-US.json` của máy hiện tại để tránh thiếu key sau khi Claude cập nhật.
5. Ghi `Localizable.strings` vào `vi-VN.lproj` và `vi_VN.lproj`.
6. Sao lưu app gốc thành `Claude.backup-before-vi-VN-<timestamp>.app`.
7. Ký lại ứng dụng, giữ entitlements và thêm `disable-library-validation`.
8. Cập nhật `~/Library/Application Support/Claude/config.json` thành `locale: "vi-VN"`.

Khi gỡ, script khôi phục bản sao lưu đầy đủ gần nhất thay vì vá ngược từng file.

## Cập Nhật Bản Dịch Khi Claude Đổi Phiên Bản

1. Trích xuất tài nguyên tiếng Anh hiện tại:

```bash
sudo /usr/bin/python3 ./LanguagePack.mac.py --extract --app /Applications/Claude.app
```

hoặc trên Windows:

```powershell
powershell -ExecutionPolicy Bypass -File .\LanguagePack.ps1 -Extract
```

2. Chạy script dịch tự động:

```bash
/usr/bin/python3 tools/translate_to_vi.py
```

3. Kiểm tra các file trong `translated-vi-VN/`.
4. Chạy lại script cài đặt để ghi bản dịch mới vào Claude.

Khi dịch thủ công, chỉ sửa value của JSON, không sửa key. Không xóa placeholder như `{count}`, `{name}`, `%s`, `<b>...</b>` hoặc các biểu thức ICU plural/select.

## Câu Hỏi Thường Gặp

**Cài xong nhưng giao diện chưa đổi sang tiếng Việt?**

- Đảm bảo Claude Desktop đã khởi động lại.
- Kiểm tra phần cài đặt ngôn ngữ của Claude và chọn tiếng Việt.
- Nếu script báo lỗi vá whitelist, có thể Claude đã đổi cấu trúc bundle JS và cần cập nhật script.

**Claude cập nhật xong bị mất tiếng Việt?**

- Claude update thường ghi đè thư mục resources. Chạy lại script cài đặt.
- Trên macOS, script sẽ trộn bản dịch với `en-US.json` hiện tại để key mới vẫn có fallback tiếng Anh thay vì bị trống.

**macOS báo "Claude.app is damaged" hoặc không mở được?**

- Chạy lại script để ký lại app.
- Nếu vẫn lỗi, gỡ gói tiếng Việt để khôi phục backup hoặc cài lại Claude Desktop chính thức.

## Ghi Công

- Gói tiếng Trung ban đầu: https://github.com/pheohu-42/Claude_zh-CN_LanguagePack
- Ý tưởng nguyên mẫu: https://linux.do/t/topic/2040184
