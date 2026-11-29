"""Core's paper (ADR 0084 decision 2; core.md "Paper", 25.11.2026; the suite's board's sheet):
what is read lies on a sheet of the book's paper, the same in every theme, its words in the
paper's inks and its one filled plate in the book's gold. The welcome's cards and a page of the
dossier lie on it."""

from harness import WowRuntime

S = "Bastians.UI.Style"
WELCOME = "Bastians.UI.Welcome"

RGB = """
function rgb(c) return math.floor(c[1] * 1000 + 0.5) .. " " .. math.floor(c[2] * 1000 + 0.5) .. " "
  .. math.floor(c[3] * 1000 + 0.5) end
function ink(fs) local r, g, b = fs:GetTextColor() return rgb({ r, g, b }) end
function tone(tex) local r, g, b = tex:GetVertexColor() return rgb({ r, g, b }) end
"""


def test_a_frame_becomes_a_sheet_of_paper(core: WowRuntime):
    core.execute(
        f"""{RGB}
        S = {S}
        F = CreateFrame("Frame", nil, UIParent)
        F:SetSize(300, 200)
        S.paper(F)
        FACE = F.paper.face
        LINE = S.text(F, 13, S.Tok(F, "text"))
        """
    )
    # the book's paper, corners 5, the tile's shadow at rest, no edge
    assert core.eval("S.painted[FACE][1] == S.C.folioPaper and FACE:Radius() == 5") is True
    assert core.eval("#F.shadow") == 8
    assert core.eval("F.shadowSpread == 12 and F.shadowDrop == 4") is True
    assert core.eval("F.paper.edge == nil and F.paper.shadow == F.shadow") is True
    # every kit part under it draws in the paper's inks: dark words, no shadow under them
    assert core.eval("F.palette == S.PaperPalette()") is True
    assert core.eval("ink(LINE) == rgb(S.Palette('parchment').C.text)") is True
    assert core.eval("S.Light(F)") is True and core.eval("S.Light(UIParent)") is False
    # the numbers of its place in a pane and of its words
    numbers = core.eval("S.PAPER")
    assert (numbers.top, numbers.side, numbers.foot) == (8, 11, 11)
    assert (numbers.padTop, numbers.padSide) == (14, 16)
    # an edge on demand (the book's pages), none again without
    core.execute("S.paper(F, { edge = true })")
    assert core.eval("F.paper.edge:IsShown() and S.painted[F.paper.edge][1] == S.C.folioPaperEdge")
    core.execute("S.paper(F)")
    assert core.eval("F.paper.edge:IsShown()") is False
    # away and back: the same parts, shown again
    core.execute("S.paper(F, false)")
    assert core.eval("FACE:IsShown()") is False and core.eval("F.palette") is None
    assert all(not t.IsShown(t) for t in core.eval("F.shadow").values())
    core.execute("S.paper(F)")
    assert core.eval("F.paper.face == FACE and FACE:IsShown() and F.palette == S.PaperPalette()")
    assert all(t.IsShown(t) for t in core.eval("F.shadow").values())
    core.execute("S.paper(F, { shadow = false })")
    assert all(not t.IsShown(t) for t in core.eval("F.shadow").values())
    assert core.errors == []


def test_the_papers_palette_is_the_paper_themes_with_the_boards_plate(core: WowRuntime):
    core.execute(
        f"""{RGB}
        S = {S}
        P, T = S.PaperPalette(), S.Palette("parchment")
        same = true
        for token, c in pairs(T.C) do if P.C[token] ~= c then same = false end end
        F = S.paper(CreateFrame("Frame", nil, UIParent))
        ON = S.action(F, {{ label = "Chosen", primary = true, icon = "done" }})
        TOOL = S.action(F, {{ label = "Choose", boxed = true }})
        OUT = S.action(UIParent, {{ label = "Next", primary = true }})
        """
    )
    assert core.eval("same") is True  # every ink of the Paper theme, unchanged
    assert core.eval("rgb(P.C.primary) == rgb(S.C.folioGold)") is True
    assert core.eval("rgb(P.C.primaryInk) == rgb(S.C.folioGoldInk)") is True
    assert core.eval("P.H.primary == S.H.folioGold") is True
    # on paper the one filled plate is the board's gold with its dark ink, the pictogram too
    assert core.eval(
        "tone(ON.face) == rgb(S.C.folioGold) and ink(ON.label) == rgb(S.C.folioGoldInk)"
    )
    assert core.eval("tone(ON.icon) == rgb(S.C.folioGoldInk)") is True
    assert core.eval("S.Contrast(P.C.primaryInk, P.C.primary)") >= 4.5
    # a tool keeps the paper's outline and ink
    assert core.eval("ink(TOOL.label) == rgb(T.C.text)") is True
    # on the table the plate stays the theme's accent with the ground's ink
    assert core.eval("tone(OUT.face) == rgb(S.C.accent) and ink(OUT.label) == rgb(S.C.bg)")
    # the Paper theme's own plate stays its red, on its table
    core.execute("S.ApplyTheme('parchment')")
    core.execute("OUT2 = S.action(UIParent, { label = 'Next', primary = true })")
    assert core.eval("tone(OUT2.face) == rgb(S.C.accent) and rgb(S.C.accent) ~= rgb(S.C.folioGold)")
    assert core.errors == []


def cards(wow: WowRuntime) -> dict:
    out = {}
    for w in wow.eval(f"{WELCOME}.canvas.widgets").values():
        spec = getattr(w, "spec", None)
        if spec is not None and getattr(spec, "id", None):
            out[spec.id] = w
    return out


def test_the_welcomes_cards_lie_on_paper(wow: WowRuntime):
    wow.start("Bastians_Core", "Bastians_Data", "Bastians_Quests", "Bastians_Map", "Bastians_Voice")
    wow.run_frames(5)
    wow.execute(f"{RGB} S = {S}")
    wow.execute(f"{WELCOME}.Show(1)")
    drawn = cards(wow)
    assert list(drawn) == ["wanderer", "scholar"]
    for way in ("wanderer", "scholar"):
        wow.execute(
            f"C = nil for _, w in ipairs({WELCOME}.canvas.widgets) do"
            f" if w.spec and w.spec.id == '{way}' then C = w end end"
        )
        # a tile of paper: the sheet, its palette, it rises under the mouse
        assert wow.eval("C.paper.face:IsShown() and C.palette == S.PaperPalette()") is True
        assert wow.eval("C.objectState") == "rest"
        wow.execute("C:GetScript('OnEnter')(C)")
        assert wow.eval("C.objectState") == "hover"
        wow.execute("C:GetScript('OnLeave')(C)")
        # the picture 150 high at the card's top, the words in the paper's ink
        assert wow.eval("C.picture:GetHeight()") == 150
        assert tuple(wow.eval("C.picture:GetPoint(1)"))[3:] == (0, 0)
        assert wow.eval("ink(C.title) == rgb(S.PaperPalette().C.text)") is True
        assert wow.eval("ink(C.gets) == rgb(S.PaperPalette().C.text)") is True
        assert tuple(wow.eval("C.title:GetPoint(1)"))[3:] == (12, -160)
        # what you get as lines, no title and no dashes
        gets = wow.eval("C.gets:GetText()")
        assert "\n" in gets and not gets.startswith("- ")
        # before a choice both say Choose, as a tool of words alone, 22 high, the small text
        assert wow.eval("C.choose.label:GetText()") == "Choose"
        assert wow.eval("C.choose.spec.boxed and not C.choose.spec.primary") is True
        assert wow.eval("C.choose:GetHeight()") == 22 and wow.eval("C.choose.spec.icon") is None
        assert tuple(wow.eval("C.choose.label:GetFont()"))[1] == 11
        assert tuple(wow.eval("C.choose:GetPoint(1)"))[3:] == (12, 10)
    wanderer, scholar = drawn["wanderer"], drawn["scholar"]
    assert wanderer.GetHeight(wanderer) == scholar.GetHeight(scholar)  # the two ways equal
    assert wanderer.GetHeight(wanderer) >= 330
    # a click on the card chooses; the chosen one's choice is the filled plate in the book's gold
    wanderer.Click(wanderer)
    assert wow.eval("Bastians.UI.Settings.PlayId()") == "wanderer"
    drawn = cards(wow)
    chosen = drawn["wanderer"].choose
    assert chosen.spec.label == "Chosen" and chosen.spec.primary is True
    # in the small capitals (lower case, so the face sets them), as the board's filled plate
    assert chosen.label.GetText(chosen.label) == wow.eval("S.SmallCaps('Chosen')")
    wow.execute(
        "W = nil for _, w in ipairs(Bastians.UI.Welcome.canvas.widgets) do"
        " if w.spec and w.spec.id == 'wanderer' then W = w end end"
    )
    assert wow.eval("tone(W.choose.face) == rgb(S.C.folioGold)") is True
    assert drawn["scholar"].choose.spec.boxed is True
    assert wow.errors == []


HOST = """
host = CreateFrame("Frame", nil, UIParent)
host:SetSize(474, 600)
dossier = Bastians.UI.Dossier(host, { ctx = { source = "test" } })
"""


def test_a_page_of_the_dossier_lies_on_paper_and_off_with_the_option(app: WowRuntime):
    app.execute(f"{RGB} S = {S}")
    app.execute(HOST)
    sheet = "dossier.paperSheet"
    assert app.eval(f"{sheet}.paper.face:IsShown() and {sheet}.palette == S.PaperPalette()")
    assert app.eval("dossier.frame.palette == S.PaperPalette()") is True
    # the sheet under the page: 8 under the frame's top, 11 from the host's sides and its foot
    top_left = tuple(app.eval(f"{sheet}:GetPoint(1)"))
    bottom_right = tuple(app.eval(f"{sheet}:GetPoint(2)"))
    assert top_left[0] == "TOPLEFT" and top_left[3:] == (11 - 8, -8)
    assert bottom_right[0] == "BOTTOMRIGHT" and bottom_right[3:] == (14 - 11, 11)
    assert app.eval(f"{sheet}:GetFrameLevel() == dossier.frame:GetFrameLevel()") is True
    assert app.eval(f"dossier.scroll:GetFrameLevel() > {sheet}:GetFrameLevel()") is True
    assert app.eval(f"dossier.bar:GetFrameLevel() > {sheet}:GetFrameLevel()") is True
    # the page's scroll inside the sheet: its words 14 and 16 from the paper's edges
    scroll = tuple(app.eval("dossier.scroll:GetPoint(1)"))
    assert scroll[0] == "TOPLEFT" and app.eval(f"select(2, dossier.scroll:GetPoint(1)) == {sheet}")
    assert scroll[3:] == (16 - 6, -(14 - 6))
    assert tuple(app.eval("dossier.scroll:GetPoint(2)"))[3:] == (-14, 8)
    # the option off: no sheet, the theme's colours, the scroll the frame's
    app.execute(
        """
        Bastians:GetModule("Core").db.profile.sheetParchment = false
        Bastians.UI.Style.ApplySkin()
        dossier:SyncPaper()
        """
    )
    assert app.eval(f"{sheet}.paper.face:IsShown()") is False
    assert app.eval("dossier.palette == nil and dossier.frame.palette == nil") is True
    assert all(not t.IsShown(t) for t in app.eval(f"{sheet}.shadow").values())
    assert app.eval("select(2, dossier.scroll:GetPoint(1)) == dossier.frame") is True
    # and back
    app.execute(
        """
        Bastians:GetModule("Core").db.profile.sheetParchment = true
        Bastians.UI.Style.ApplySkin()
        dossier:SyncPaper()
        """
    )
    assert app.eval(f"{sheet}.paper.face:IsShown() and dossier.palette == S.PaperPalette()")
    assert app.eval(f"select(2, dossier.scroll:GetPoint(1)) == {sheet}") is True
    assert app.errors == []


def test_the_here_column_never_lies_on_paper(app: WowRuntime):
    app.execute(
        f"""S = {S}
        host = CreateFrame("Frame", nil, UIParent)
        host:SetSize(300, 600)
        here = Bastians.UI.Dossier(host, {{ here = true }})"""
    )
    assert app.eval("here.palette == nil and here.paperSheet.paper == nil") is True
    assert app.eval("select(2, here.scroll:GetPoint(1)) == here.frame") is True
    assert app.errors == []


def test_a_picture_takes_the_papers_round_corners(core: WowRuntime):
    """ "round the pictures". A mask of radius x radius on each named corner
    (Media/Corner*, clamped), added to a texture once; a mask file the client has not loaded yet
    (a new file before a full restart) is left out, so the corner stays square and the picture
    shows (a mask that does not load hides the whole picture)."""
    core.execute(
        f"""S = {S}
        F = CreateFrame("Frame", nil, UIParent)
        F:SetSize(300, 150)
        T = F:CreateTexture(nil, "ARTWORK")
        S.roundTexture(S.roundCorners(F, {{ corners = "top" }}), T)
        S.roundTexture(F, T)"""
    )
    assert core.eval("T:GetNumMaskTextures()") == 2  # once, though asked twice
    for i, corner in ((1, "TOPLEFT"), (2, "TOPRIGHT")):
        mask = f"F.roundMasks[{i}]"
        assert core.eval(f"{mask}:GetTexture() == S.CORNER_MASKS.{corner}") is True
        assert core.eval(f"{mask}:GetWidth() == 5 and {mask}:GetHeight() == 5") is True
        point = tuple(core.eval(f"{mask}:GetPoint(1)"))
        assert point[0] == corner and point[2] == corner and point[3:] == (0, 0)
    assert core.eval("T.masks[1] == F.roundMasks[1] and T.masks[2] == F.roundMasks[2]") is True
    # the files the client has not seen: no mask, the picture whole
    core.execute(
        "Mock.unseen = {} for _, path in pairs(S.CORNER_MASKS) do Mock.unseen[path] = true end"
        " H = CreateFrame('Frame', nil, UIParent) V = H:CreateTexture()"
        " S.roundTexture(S.roundCorners(H, { corners = 'top' }), V)"
        " Mock.unseen = nil"
    )
    assert core.eval("V:GetNumMaskTextures()") == 0 and core.eval("#H.roundMasks") == 0
    assert core.errors == []


def test_a_texture_takes_three_masks_at_most(core: WowRuntime):
    """Forever, 25.11.2026, build 71091: the fourth AddMaskTexture on a texture raised "Texture
    already has the maximum number of mask textures (3)" and the book's front stayed empty. A
    texture asked for four corners takes three; the mock refuses a fourth as the game does."""
    core.execute(
        f"""S = {S}
        G = CreateFrame("Frame", nil, UIParent)
        G:SetSize(300, 150)
        U = G:CreateTexture()
        S.roundTexture(S.roundCorners(G, {{ radius = 6 }}), U)"""
    )
    assert core.eval("S.MAX_MASKS") == 3 and core.eval("#G.roundMasks") == 4
    assert core.eval("G.roundMasks[3]:GetWidth()") == 6
    assert core.eval("U:GetNumMaskTextures()") == 3
    ok, err = core.eval("pcall(U.AddMaskTexture, U, G.roundMasks[4])")
    assert ok is False and "maximum number of mask textures (3)" in err
    assert core.errors == []


def test_a_cover_rounds_four_corners_in_two_halves(core: WowRuntime):
    """A texture over the whole picture: the upper half takes the top corners, the lower the
    bottom ones, the drawing's coordinates split at the middle."""
    core.execute(
        f"""S = {S}
        F = CreateFrame("Frame", nil, UIParent)
        F:SetSize(300, 150)
        S.roundCorners(F, {{ radius = 6 }})
        C = S.roundCover(F, "ARTWORK")
        C:SetTexture("Interface\\\\Art\\\\X")
        C:SetTexCoord(0, 1, 0.2, 0.6)
        C:Hide()"""
    )
    for half, corners in (
        ("top", ("TOPLEFT", "TOPRIGHT")),
        ("foot", ("BOTTOMLEFT", "BOTTOMRIGHT")),
    ):
        assert core.eval(f"C.{half}:GetNumMaskTextures()") == 2
        got = {core.eval(f"C.{half}.masks[{i}].corner") for i in (1, 2)}
        assert got == set(corners)
        assert core.eval(f"C.{half}:GetTexture()") == "Interface\\Art\\X"
        assert core.eval(f"C.{half}:IsShown()") is False
    assert tuple(core.eval("C.top:GetPoint(2)"))[2] == "RIGHT"
    assert tuple(core.eval("C.foot:GetPoint(1)"))[2] == "LEFT"
    top = core.eval("C.top.texCoord")
    foot = core.eval("C.foot.texCoord")
    assert [round(top[i], 6) for i in (1, 2, 3, 4)] == [0, 1, 0.2, 0.4]
    assert [round(foot[i], 6) for i in (1, 2, 3, 4)] == [0, 1, 0.4, 0.6]
    assert core.eval("C:GetTexture()") == "Interface\\Art\\X"
    assert core.errors == []


def test_a_tile_takes_the_corners_it_reaches(core: WowRuntime):
    """A painting's tile, anchored at the picture's top left: the corners whose square it
    overlaps, again when the pool lays it elsewhere."""
    core.execute(
        f"""S = {S}
        F = CreateFrame("Frame", nil, UIParent)
        F:SetSize(300, 150)
        S.roundCorners(F, {{ radius = 6 }})
        T = F:CreateTexture()
        function lay(x, y, w, h)
          T:ClearAllPoints()
          T:SetPoint("TOPLEFT", F, "TOPLEFT", x, -y)
          T:SetSize(w, h)
          S.roundTile(F, T)
          local out = {{}}
          for _, m in ipairs(T.masks or {{}}) do out[#out + 1] = m.corner end
          table.sort(out)
          return table.concat(out, " ")
        end"""
    )
    # the left side, full height
    assert core.eval("lay(-40, -20, 230, 200)") == "BOTTOMLEFT TOPLEFT"
    assert core.eval("lay(100, 20, 100, 100)") == ""  # the middle: none
    assert core.eval("lay(150, -10, 200, 80)") == "TOPRIGHT"
    assert core.eval("lay(0, 0, 300, 150)") == "BOTTOMLEFT TOPLEFT TOPRIGHT"  # never a fourth
    assert core.errors == []


def test_the_welcomes_pictures_are_round(wow: WowRuntime):
    wow.start("Bastians_Core", "Bastians_Data", "Bastians_Quests", "Bastians_Map", "Bastians_Voice")
    wow.run_frames(5)
    wow.execute(f"S = {S} {WELCOME}.Show(1)")
    for w in cards(wow).values():
        assert w.picture.GetNumMaskTextures(w.picture) == 2  # the paper's top corners
    assert wow.errors == []
