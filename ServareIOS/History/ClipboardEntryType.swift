import Foundation

enum EntryType {
    case text(String)
    case image(String, URL)
    case file(String, URL)
}
