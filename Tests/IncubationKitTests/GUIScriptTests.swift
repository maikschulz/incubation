import Foundation
import Testing
@testable import IncubationKit

@Suite struct GUIScriptTests {
    @Test func textModuleReadsNumberedStrings() {
        let module = TextModule(text: """
            * a comment
            %:000,"Please Wait...";;
            %:007,"Exit Game";;	* Ver035
            %:011,"----";; %:011;"";;		* ignore it
            %:012:"colon form";;
            """)
        #expect(module[0] == "Please Wait..." && module[7] == "Exit Game" && module[11] == "----" && module[12] == "colon form")
        #expect(module[99] == nil)
    }

    @Test func aScreenIsItsElementsInOrder() {
        let script = GUIScript(text: """
            [LCL]
            :MainMenu;
              GUI_SetWindow (0,0,640,480);
              GUI_SetText (0_txtID,2_fntID,100_WinText,500_x,50_y,0_Style,1_cX,3_cA,0_cB,0_cC,1_Format);
              GUI_SetButton (0_gdtID,0_fntID,101_WinText,0_Library,280_x,080_y,6_Width,1_PressDown);	* start campaign
              GUI_SetIcon (25_gdtID,30_Library,425_x,065_y);
              GUI_SetTextOnly (00_gdtID,0_fntID,071_WinText,130_x,070_y,240_Width,30_Height);
              [END]
            :Other:
              GUI_SetWindow (0,0,640,480);
            """)
        #expect(script["MainMenu"] == [
            .window(x: 0, y: 0, width: 640, height: 480),
            .text(id: 0, font: 2, text: 100, x: 500, y: 50, style: 0, colors: [1, 3, 0, 0], format: 1),
            .button(id: 0, font: 0, text: 101, library: 0, x: 280, y: 80, width: 6),
            .icon(id: 25, library: 30, x: 425, y: 65),
            .textOnly(id: 0, font: 0, text: 71, x: 130, y: 70, width: 240, height: 30),
        ])
        #expect(script["Other"].count == 1 && script["Missing"].isEmpty)
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalGUITests {
    @Test func theMenuScriptsAndTheirTextsAreThere() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let menu = try data.loadGUIScript("a"), texts = try data.loadTextModule("a")
        let buttons = menu["MainMenu"].compactMap { element -> String? in
            if case .button(_, _, let text, _, _, _, _) = element { return texts[text] } else { return nil }
        }
        #expect(buttons.count == 6 && buttons.first?.isEmpty == false, "\(buttons)")
        let briefing = try data.loadGUIScript("b")["Briefing"]
        #expect(briefing.count >= 5)
    }
}
