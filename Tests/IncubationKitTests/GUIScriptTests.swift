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
            %:091;"Skills";;		*	Skillpoint . listboxentry
            """)
        #expect(module[0] == "Please Wait..." && module[7] == "Exit Game" && module[11] == "----" && module[12] == "colon form" && module[91] == "Skills", "`Txtmod_b` 91...93 are written with a semicolon")
        #expect(module[99] == nil)
    }

    @Test func textModuleKeepsTheCommentedOutTextsApart() {
        let module = TextModule(text: """
            *%:035,"Your deploy positions";;
            %:030,"Briefing";;
            """)
        #expect(module[35] == nil && module.commented[35] == "Your deploy positions" && module[30] == "Briefing" && module.commented[30] == nil)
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

@Suite struct GUIScriptFieldTests {
    @Test func inputFieldsListRowsAndTheSecondTextOnlyFormAreRead() {
        let script = GUIScript(text: """
            :Leveloptions;
            GUI_SetListbox (0_gdtID,0_fntID,113_WinText,12_Library,060_x,120_y,8_Width);
            GUI_SetTextButton (12_gdtID,0_fntID,124_WinText,6_Library,505_x,200_y,2_Width);
            GUI_SetTextOnly2 (00_gdtID,1_fntID,05_WinText,290_x,420_y,60_Width,30_Height);
            """)
        #expect(script["Leveloptions"] == [
            .listbox(id: 0, font: 0, text: 113, style: 12, x: 60, y: 120, width: 8),
            .textButton(id: 12, font: 0, text: 124, style: 6, x: 505, y: 200, width: 2),
            .textOnly(id: 0, font: 1, text: 5, x: 290, y: 420, width: 60, height: 30),
        ])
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

@Suite struct BriefingTests {
    private let text = """
        Briefing
        *
        {:A0}
        {§1}Mission Description:{§0}@
        {#1}
        @Some Scay'Ger have shown up
         in the factory halls.@
        {#0}
        @@{§1}Victory Conditions:{§0}@@
        @All must die.{*}
        {:C0}
        {§1}Tips:{§0}@
        @- Keep together.{*}
        PIC {:00}br_100_0| X {:01}430| Y {:02}100| DESC1 {:03}Eliminate all Scay'Ger.|
        PIC {:50}br_100_2| X {:51}310| Y {:52}070| DESC1 {:53}Concentrate your firepower.|
        """

    @Test func theBriefingIsLinesWithHeadingsAndPicturesWithPositions() {
        let briefing = Briefing(text: text)
        let nonEmpty = briefing.full.filter { !$0.text.isEmpty }
        #expect(nonEmpty.map(\.text) == ["Mission Description:", "Some Scay'Ger have shown up in the factory halls.", "Victory Conditions:", "All must die."])
        #expect(nonEmpty.map(\.isHeading) == [true, false, true, false])
        #expect(nonEmpty.map(\.colour) == [0, 1, 0, 0], "`{#n}` is the colour of what follows (0 white, 1 grey), not an indent")
        #expect(briefing.tips.filter { !$0.text.isEmpty }.map(\.text) == ["Tips:", "- Keep together."])
        #expect(briefing.pictures == [Briefing.Picture(name: "br_100_0", x: 430, y: 100, caption: "Eliminate all Scay'Ger.", isTip: false),
                                      Briefing.Picture(name: "br_100_2", x: 310, y: 70, caption: "Concentrate your firepower.", isTip: true)])
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalBriefingTests {
    @Test func theFirstMissionsBriefingReads() throws {
        let briefing = try GameData(root: GameData.defaultRoot).loadBriefing(forMission: "_C_100")
        #expect(briefing.full.contains { $0.text.contains("Scay'Ger") } && briefing.pictures.count >= 4)
        #expect(briefing.short.contains { $0.isHeading })
    }
}
