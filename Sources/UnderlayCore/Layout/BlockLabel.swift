import Foundation

public enum BlockLabel {
    /// How far down the text of a block moves so that it can be read while the block's top is scrolled away.
    /// `top` is where the text would be without moving, measured from the top of the visible part; `room` is
    /// how far it can move and still be inside its block.
    public static func offset(top: CGFloat, room: CGFloat) -> CGFloat {
        min(max(0, -top), max(0, room))
    }
}
