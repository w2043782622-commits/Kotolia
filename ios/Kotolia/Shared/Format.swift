import Foundation

func timeLabel(_ ms: Int) -> String {
  let s = max(0, ms / 1000)
  return (s >= 3600 ? "\(s/3600):" : "") + String(format: "%02d:%02d", s / 60 % 60, s % 60)
}
func sizeLabel(_ bytes: Int) -> String {
  ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
}

/// Today, yesterday, or the date with its weekday. Earlier years show the year instead.
func dayTitle(_ day: Date, today: Date, locale: Locale) -> String {
  let calendar = Calendar.current
  let style = DateFormatter()
  style.locale = locale
  let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: today)).day ?? 0
  if age == 0 || age == 1 {
    style.dateStyle = .long
    style.timeStyle = .none
    style.doesRelativeDateFormatting = true
  } else {
    style.setLocalizedDateFormatFromTemplate(calendar.isDate(day, equalTo: today, toGranularity: .year) ? "MMMMdEEEE" : "yMMMMd")
  }
  return style.string(from: day)
}
