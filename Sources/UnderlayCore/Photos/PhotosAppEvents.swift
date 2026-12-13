import Foundation

/// The event with which Photos shows one photo. It is the command `spotlight media item id "…"` of the app's
/// scripting dictionary ("Show the image … in the application"), where an item's ID is its PhotoKit identifier.
public enum PhotosAppEvents {
    public static let bundleID = "com.apple.Photos"

    public static func show(_ id: PhotoItem.ID, target: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: fourCharCode("IPXS"), eventID: fourCharCode("spot"), targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        let item = NSAppleEventDescriptor.record()
        item.setDescriptor(.init(typeCode: fourCharCode("IPmi")), forKeyword: fourCharCode("want"))
        item.setDescriptor(.null(), forKeyword: fourCharCode("from"))
        item.setDescriptor(.init(enumCode: fourCharCode("ID  ")), forKeyword: fourCharCode("form"))
        item.setDescriptor(.init(string: id), forKeyword: fourCharCode("seld"))
        if let specifier = item.coerce(toDescriptorType: fourCharCode("obj ")) { event.setParam(specifier, forKeyword: fourCharCode("----")) }
        return event
    }
}
