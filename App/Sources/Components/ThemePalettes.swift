// Erzeugt von Design/Themes/gen.py aus Design/Themes/palette.py – nicht von Hand ändern.
// Kontrastwerte: Design/Themes/README.md.

extension ThemePalette {
    /// Farbwerte je Grund × Akzent (hell, dunkel) als 0xRRGGBB.
    static func values(ground: ThemeGround, accent: ThemeAccent) -> ThemePalette {
        switch (ground, accent) {
        case (.papier, .braun):
            .init(ground: .init(0xF7F3EA, 0x1C1916), card: .init(0xFFFAF0, 0x26221E), margin: .init(0xEFE7D8, 0x211D19), line: .init(0xE6DCCB, 0x3A332C), ink: .init(0x2A2520, 0xEDE6DA), inkSecondary: .init(0x6F6252, 0xB3A794), accent: .init(0x8A5A2B, 0xD09B66), accentDeep: .init(0x5E3C1B, 0xE8BE90), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xEAD9B8, 0x5A4426), removed: .init(0xB5523B, 0xE08A72))
        case (.papier, .blau):
            .init(ground: .init(0xF7F3EA, 0x1C1916), card: .init(0xFFFAF0, 0x26221E), margin: .init(0xEFE7D8, 0x211D19), line: .init(0xE6DCCB, 0x3A332C), ink: .init(0x2A2520, 0xEDE6DA), inkSecondary: .init(0x6F6252, 0xB3A794), accent: .init(0x2A4DB0, 0x8EAAF5), accentDeep: .init(0x1B3478, 0xBACCFA), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xD0D4E2, 0x454B5E), removed: .init(0xB5523B, 0xE08A72))
        case (.papier, .gruen):
            .init(ground: .init(0xF7F3EA, 0x1C1916), card: .init(0xFFFAF0, 0x26221E), margin: .init(0xEFE7D8, 0x211D19), line: .init(0xE6DCCB, 0x3A332C), ink: .init(0x2A2520, 0xEDE6DA), inkSecondary: .init(0x6F6252, 0xB3A794), accent: .init(0x22684A, 0x7CC4A0), accentDeep: .init(0x154630, 0xAADDC2), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xCEDACB, 0x405345), removed: .init(0xB5523B, 0xE08A72))
        case (.papier, .bordeaux):
            .init(ground: .init(0xF7F3EA, 0x1C1916), card: .init(0xFFFAF0, 0x26221E), margin: .init(0xEFE7D8, 0x211D19), line: .init(0xE6DCCB, 0x3A332C), ink: .init(0x2A2520, 0xEDE6DA), inkSecondary: .init(0x6F6252, 0xB3A794), accent: .init(0x8C2443, 0xE58CA4), accentDeep: .init(0x5E142C, 0xF2B8C8), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xE6CBCA, 0x5F4246), removed: .init(0xA84C0E, 0xF0A060))
        case (.papier, .pflaume):
            .init(ground: .init(0xF7F3EA, 0x1C1916), card: .init(0xFFFAF0, 0x26221E), margin: .init(0xEFE7D8, 0x211D19), line: .init(0xE6DCCB, 0x3A332C), ink: .init(0x2A2520, 0xEDE6DA), inkSecondary: .init(0x6F6252, 0xB3A794), accent: .init(0x6F3A7D, 0xC79AD8), accentDeep: .init(0x4A2354, 0xDEC2E8), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xDFD0D7, 0x564656), removed: .init(0xB5523B, 0xE08A72))
        case (.papier, .graphit):
            .init(ground: .init(0xF7F3EA, 0x1C1916), card: .init(0xFFFAF0, 0x26221E), margin: .init(0xEFE7D8, 0x211D19), line: .init(0xE6DCCB, 0x3A332C), ink: .init(0x2A2520, 0xEDE6DA), inkSecondary: .init(0x6F6252, 0xB3A794), accent: .init(0x434A54, 0xB9C1CC), accentDeep: .init(0x262B31, 0xDCE1E7), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xD6D3CE, 0x525252), removed: .init(0xB5523B, 0xE08A72))
        case (.weiss, .braun):
            .init(ground: .init(0xFFFFFF, 0x1B1B1D), card: .init(0xF4F5F7, 0x262628), margin: .init(0xF7F8FA, 0x212123), line: .init(0xE2E4E8, 0x3A3A3D), ink: .init(0x18191C, 0xEDEDEF), inkSecondary: .init(0x5E626A, 0xA9ABB2), accent: .init(0x8A5A2B, 0xD09B66), accentDeep: .init(0x5E3C1B, 0xE8BE90), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xDDD3CA, 0x59493B), removed: .init(0xB5523B, 0xE08A72))
        case (.weiss, .blau):
            .init(ground: .init(0xFFFFFF, 0x1B1B1D), card: .init(0xF4F5F7, 0x262628), margin: .init(0xF7F8FA, 0x212123), line: .init(0xE2E4E8, 0x3A3A3D), ink: .init(0x18191C, 0xEDEDEF), inkSecondary: .init(0x5E626A, 0xA9ABB2), accent: .init(0x2A4DB0, 0x8EAAF5), accentDeep: .init(0x1B3478, 0xBACCFA), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xC8D0E7, 0x454E66), removed: .init(0xB5523B, 0xE08A72))
        case (.weiss, .gruen):
            .init(ground: .init(0xFFFFFF, 0x1B1B1D), card: .init(0xF4F5F7, 0x262628), margin: .init(0xF7F8FA, 0x212123), line: .init(0xE2E4E8, 0x3A3A3D), ink: .init(0x18191C, 0xEDEDEF), inkSecondary: .init(0x5E626A, 0xA9ABB2), accent: .init(0x22684A, 0x7CC4A0), accentDeep: .init(0x154630, 0xAADDC2), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xC6D6D1, 0x40554C), removed: .init(0xB5523B, 0xE08A72))
        case (.weiss, .bordeaux):
            .init(ground: .init(0xFFFFFF, 0x1B1B1D), card: .init(0xF4F5F7, 0x262628), margin: .init(0xF7F8FA, 0x212123), line: .init(0xE2E4E8, 0x3A3A3D), ink: .init(0x18191C, 0xEDEDEF), inkSecondary: .init(0x5E626A, 0xA9ABB2), accent: .init(0x8C2443, 0xE58CA4), accentDeep: .init(0x5E142C, 0xF2B8C8), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xDDC7CF, 0x5F454D), removed: .init(0xA84C0E, 0xF0A060))
        case (.weiss, .pflaume):
            .init(ground: .init(0xFFFFFF, 0x1B1B1D), card: .init(0xF4F5F7, 0x262628), margin: .init(0xF7F8FA, 0x212123), line: .init(0xE2E4E8, 0x3A3A3D), ink: .init(0x18191C, 0xEDEDEF), inkSecondary: .init(0x5E626A, 0xA9ABB2), accent: .init(0x6F3A7D, 0xC79AD8), accentDeep: .init(0x4A2354, 0xDEC2E8), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xD7CCDC, 0x56495D), removed: .init(0xB5523B, 0xE08A72))
        case (.weiss, .graphit):
            .init(ground: .init(0xFFFFFF, 0x1B1B1D), card: .init(0xF4F5F7, 0x262628), margin: .init(0xF7F8FA, 0x212123), line: .init(0xE2E4E8, 0x3A3A3D), ink: .init(0x18191C, 0xEDEDEF), inkSecondary: .init(0x5E626A, 0xA9ABB2), accent: .init(0x434A54, 0xB9C1CC), accentDeep: .init(0x262B31, 0xDCE1E7), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xCDCFD3, 0x525459), removed: .init(0xB5523B, 0xE08A72))
        case (.stein, .braun):
            .init(ground: .init(0xEDEFF1, 0x1A1F24), card: .init(0xF8F9FA, 0x242A31), margin: .init(0xE4E7EA, 0x1F252B), line: .init(0xD6DADF, 0x38414B), ink: .init(0x22272D, 0xE5EAEF), inkSecondary: .init(0x55606B, 0xA2ACB7), accent: .init(0x8A5A2B, 0xD09B66), accentDeep: .init(0x5E3C1B, 0xE8BE90), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xE0D6CC, 0x584C41), removed: .init(0xB5523B, 0xE08A72))
        case (.stein, .blau):
            .init(ground: .init(0xEDEFF1, 0x1A1F24), card: .init(0xF8F9FA, 0x242A31), margin: .init(0xE4E7EA, 0x1F252B), line: .init(0xD6DADF, 0x38414B), ink: .init(0x22272D, 0xE5EAEF), inkSecondary: .init(0x55606B, 0xA2ACB7), accent: .init(0x2A4DB0, 0x8EAAF5), accentDeep: .init(0x1B3478, 0xBACCFA), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xCBD3EA, 0x44506C), removed: .init(0xB5523B, 0xE08A72))
        case (.stein, .gruen):
            .init(ground: .init(0xEDEFF1, 0x1A1F24), card: .init(0xF8F9FA, 0x242A31), margin: .init(0xE4E7EA, 0x1F252B), line: .init(0xD6DADF, 0x38414B), ink: .init(0x22272D, 0xE5EAEF), inkSecondary: .init(0x55606B, 0xA2ACB7), accent: .init(0x22684A, 0x7CC4A0), accentDeep: .init(0x154630, 0xAADDC2), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xC9D9D3, 0x3E5852), removed: .init(0xB5523B, 0xE08A72))
        case (.stein, .bordeaux):
            .init(ground: .init(0xEDEFF1, 0x1A1F24), card: .init(0xF8F9FA, 0x242A31), margin: .init(0xE4E7EA, 0x1F252B), line: .init(0xD6DADF, 0x38414B), ink: .init(0x22272D, 0xE5EAEF), inkSecondary: .init(0x55606B, 0xA2ACB7), accent: .init(0x8C2443, 0xE58CA4), accentDeep: .init(0x5E142C, 0xF2B8C8), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xE0CAD2, 0x5E4754), removed: .init(0xA84C0E, 0xF0A060))
        case (.stein, .pflaume):
            .init(ground: .init(0xEDEFF1, 0x1A1F24), card: .init(0xF8F9FA, 0x242A31), margin: .init(0xE4E7EA, 0x1F252B), line: .init(0xD6DADF, 0x38414B), ink: .init(0x22272D, 0xE5EAEF), inkSecondary: .init(0x55606B, 0xA2ACB7), accent: .init(0x6F3A7D, 0xC79AD8), accentDeep: .init(0x4A2354, 0xDEC2E8), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xDACFDE, 0x554C63), removed: .init(0xB5523B, 0xE08A72))
        case (.stein, .graphit):
            .init(ground: .init(0xEDEFF1, 0x1A1F24), card: .init(0xF8F9FA, 0x242A31), margin: .init(0xE4E7EA, 0x1F252B), line: .init(0xD6DADF, 0x38414B), ink: .init(0x22272D, 0xE5EAEF), inkSecondary: .init(0x55606B, 0xA2ACB7), accent: .init(0x434A54, 0xB9C1CC), accentDeep: .init(0x262B31, 0xDCE1E7), onAccent: .init(0xFFFFFF, 0x141210), inserted: .init(0xD0D2D5, 0x515760), removed: .init(0xB5523B, 0xE08A72))
        }
    }
}
