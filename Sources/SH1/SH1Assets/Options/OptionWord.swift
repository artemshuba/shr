/// The words of the options, by their offsets in OPTION.BIN. The PAL release has them in English alone.
package enum OptionWord: Int, CaseIterable, Sendable {
    // The main page.
    case title = 0x188, exit = 0x198, brightness = 0x1a0, controller = 0x1b4, screenPosition = 0x1c8
    case vibration = 0x1d8, autoLoad = 0x1e4, sound = 0x1f0, musicVolume = 0x1f8, effectsVolume = 0x204
    case language = 0x210
    // The second page.
    case extraTitle = 0xd0, weaponControl = 0xe4, bloodColor = 0xf4, viewControl = 0x100, retreatTurn = 0x110
    case movement = 0x120, autoAiming = 0x140, viewMode = 0x14c, bulletFactor = 0x158
    // What a value can be.
    case press = 0x418, `switch` = 0x420, normal = 0x428, green = 0x430, violet = 0x438, black = 0x440
    case reverse = 0x44c, on = 0x454, off = 0x458, selfView = 0x45c
    case stereo = 0x610, mono = 0x618
    case english = 0x624, german = 0x62c, french = 0x634, spanish = 0x63c, italian = 0x644
    // The other pages.
    case brightnessHint = 0x6fc, level = 0x73c, column = 0x6f4, row = 0x6f8
    case padExit = 0x7b0, firstPreset = 0x7a8, secondPreset = 0x7a0, thirdPreset = 0x798
    case enter = 0x814, cancel = 0x80c, skip = 0x804, action = 0x7fc, aim = 0x7f8, light = 0x7f0, run = 0x7ec
    case view = 0x7e4, stepLeft = 0x7dc, stepRight = 0x7d4, pause = 0x7cc, item = 0x7c4, map = 0x7c0, option = 0x7b8

    /// The words for the number of bullets in a box, from x1 to x6, stand one after the other.
    static let bulletFactors = 0x468, bulletFactorSize = 4, bulletFactorCount = 6
}
