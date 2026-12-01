---
inclusion: always
---

# iOS 12 compatibility

- Target iOS 12.0, with iPhone 6 on iOS 12.5.7 as the first device to test.
- Use UIKit with an app delegate and no scene lifecycle. Use UIImagePickerController and URLSession data tasks with completion handlers.
- Do not use SwiftUI, Swift concurrency, Combine, SF Symbols, or PHPicker in the first release.
- Track static checks, compilation, signed installation, and on-device tests separately. One does not prove another.
