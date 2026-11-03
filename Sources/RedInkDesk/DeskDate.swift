import Foundation

package extension Date {
    /// The one stamp the desk prints: "3 Nov, 17:11". A sitting is dated to the
    /// minute so two attempts on the same evening can be told apart.
    var shortStamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, HH:mm"
        return formatter.string(from: self)
    }
}
