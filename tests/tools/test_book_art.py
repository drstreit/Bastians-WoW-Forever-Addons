"""tools/book_art.py: a picture becomes a 1024 x 512 BLP2 with DXT1 and its mipmaps (the header the
map art's check reads, a texture Pillow decodes back to the picture) and a 1024 x 512 JPEG, both
cut to 2:1 from the middle; only pictures of pages are installed, stale textures go, and the same
picture gives the same bytes."""

import importlib.util
import struct
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "pipeline"))
spec = importlib.util.spec_from_file_location("book_art", ROOT / "tools" / "book_art.py")
book_art = importlib.util.module_from_spec(spec)
spec.loader.exec_module(book_art)

Image = pytest.importorskip("PIL.Image")


def picture(path: Path, size=(1376, 768)) -> Path:
    """A 16:9 test picture: a red band in the middle third, blue above and below it."""
    im = Image.new("RGB", size, (30, 60, 200))
    w, h = size
    for y in range(h // 3, 2 * h // 3):
        for x in range(0, w, 1):
            im.putpixel((x, y), (200, 40, 30))
    im.save(path, "JPEG", quality=95)
    return path


def test_the_game_texture_is_a_dxt1_blp_with_its_mipmaps(tmp_path):
    from bastians_build.overview import texture_size

    data = book_art.game_texture(picture(tmp_path / "p.jpg"))
    blp = tmp_path / "p.blp"
    blp.write_bytes(data)
    assert texture_size(blp) == (1024, 512)
    sizes = struct.unpack("<16I", data[20 + 64 : 20 + 128])
    assert [s for s in sizes if s] == [
        max(1, (1024 >> i) // 4) * max(1, (512 >> i) // 4) * 8 for i in range(11)
    ]
    with Image.open(blp) as im:
        decoded = im.convert("RGB")
    assert decoded.size == (1024, 512)
    r, _, b = decoded.getpixel((512, 256))  # the red band survives the compression
    assert r > 150 and b < 90
    assert book_art.game_texture(tmp_path / "p.jpg") == data  # deterministic


def test_a_flat_block_has_one_colour_and_the_web_picture_is_1024_by_512(tmp_path):
    flat = book_art.dxt1_block([(10, 20, 30)] * 16)
    c0, c1, bits = struct.unpack("<HHI", flat)
    assert c0 == c1 and bits == 0
    with Image.open(
        __import__("io").BytesIO(book_art.web_image(picture(tmp_path / "w.jpg")))
    ) as im:
        assert im.format == "JPEG" and im.size == (1024, 512)


def test_install_takes_pages_only_and_removes_stale_textures(tmp_path):
    art = tmp_path / "art"
    art.mkdir()
    picture(art / "baeldun-dig.jpg", (320, 180))
    picture(art / "not-a-page.jpg", (320, 180))
    packs = tmp_path / "packs"
    stale = packs / book_art.ADDON / book_art.ART_DIR / "retired-page.blp"
    stale.parent.mkdir(parents=True)
    stale.write_bytes(b"old")
    done = book_art.install(art, packs, {"baeldun-dig", "bandage-bargain"})
    assert done == ["baeldun-dig"]
    target = packs / book_art.ADDON / book_art.ART_DIR
    assert sorted(p.name for p in target.iterdir()) == ["baeldun-dig.blp"]
    first = (target / "baeldun-dig.blp").stat().st_mtime_ns
    assert book_art.install(art, packs, {"baeldun-dig"}) == ["baeldun-dig"]
    assert (target / "baeldun-dig.blp").stat().st_mtime_ns == first  # unchanged picture: kept
    # a texture of an older size rule is made again, although it is newer than its picture
    # (24.11.2026: the 2.9.0 build kept the front pictures at 512 x 256 from 30.10.)
    blp = target / "baeldun-dig.blp"
    small = book_art.blp_dxt1(Image.new("RGB", (512, 256), (0, 0, 0)))
    blp.write_bytes(small)
    assert book_art.blp_size(blp) == (512, 256) != book_art.texture_size_of(art / "baeldun-dig.jpg")
    assert book_art.install(art, packs, {"baeldun-dig"}) == ["baeldun-dig"]
    assert book_art.blp_size(blp) == book_art.texture_size_of(art / "baeldun-dig.jpg")
    assert book_art.install(tmp_path / "none", packs, {"baeldun-dig"}) == []
    assert not (target / "baeldun-dig.blp").exists()


def test_the_page_ids_are_the_books_pages():
    ids = book_art.page_ids()
    assert {"baeldun-dig", "preface"} <= ids and "README" not in ids


def test_the_books_own_pages_bring_their_pictures(tmp_path):
    """the title page, What's new, the index and the bookmarks have pictures,
    fixed ones from content/strategies/art/front; the pages' pictures stay as they were."""
    if not book_art.FRONT.is_dir():
        pytest.skip("the book's art folder is private (tools/publish.py PRIVATE): the public copy")
    assert {p.stem for p in book_art.FRONT.glob("*.jpg")} == set(book_art.FRONT_IDS)
    assert not book_art.FRONT_IDS & book_art.page_ids()  # never a page's id
    art = tmp_path / "art"
    art.mkdir()
    picture(art / "baeldun-dig.jpg", (320, 180))
    front = tmp_path / "front"
    front.mkdir()
    picture(front / "title.jpg", (320, 180))
    picture(front / "chapter-one.jpg", (320, 180))  # not one of the book's own pages
    packs = tmp_path / "packs"
    done = book_art.install(art, packs, {"baeldun-dig"}, front=front)
    assert done == ["baeldun-dig", "title"]
    # without the export's pictures the book's own still come
    assert book_art.install(None, packs, {"baeldun-dig"}, front=front) == ["title"]


def test_the_world_picture_ships_whole_and_large(tmp_path):
    """ADR 0057: its pixels are coordinates: nothing is trimmed, at the size the Lua expects."""
    path = tmp_path / "world.jpg"
    picture(path, (2048, 1024))
    data = book_art.game_texture(path)
    assert data[:4] == b"BLP2"
    width, height = struct.unpack_from("<II", data, 12)
    assert (width, height) == book_art.WHOLE["world"] == (2048, 1024)
    assert "world" in book_art.FRONT_IDS


def test_numpy_writes_the_same_blocks_as_the_loop():
    """The fast blocks (23.11.2026: a 2K texture took half a minute in the loop) are the loop's
    bytes: a noisy picture whose size is no multiple of four, and a flat one."""
    pytest.importorskip("numpy")
    import random

    rnd = random.Random(7)
    noisy = Image.new("RGB", (37, 22))
    noisy.putdata(
        [(rnd.randrange(256), rnd.randrange(256), rnd.randrange(256)) for _ in range(37 * 22)]
    )
    soft = Image.new("RGB", (64, 32))
    soft.putdata([(x * 3 % 256, (x + y) % 256, y * 7 % 256) for y in range(32) for x in range(64)])
    for image in (noisy, soft, Image.new("RGB", (8, 8), (10, 20, 30)), Image.new("RGB", (1, 1))):
        assert book_art.dxt1(image) == book_art.dxt1(image, fast=False)


def test_a_picture_drawn_at_2k_ships_at_2048_and_none_is_enlarged(tmp_path):
    """Round 4's drawings are 2,752 x 1,536 and ship at 2,048 x 1,024 (book-look.md 10.6); the
    first pictures (1,376 x 768) stay 1,024 x 512."""
    from bastians_build.overview import texture_size

    assert book_art.game_size(2532) == (2048, 1024) and book_art.game_size(1266) == (1024, 512)
    large = tmp_path / "large.blp"
    large.write_bytes(book_art.game_texture(picture(tmp_path / "large.jpg", (2752, 1536))))
    assert texture_size(large) == (2048, 1024)
    assert 1_390_000 < large.stat().st_size < 1_410_000  # the size a pack's budget counts with


def test_a_wonders_drawing_is_installed_by_its_dashed_name(tmp_path):
    """`[scenes]` of wonders.toml names what round 4 drew; a wonder's file writes the colon of
    its id as a dash; a picture named after nothing the book has stays out, and so does a
    chapter's entrance, which no part of the book draws yet."""
    content = tmp_path / "content"
    (content / "gold").mkdir(parents=True)
    (content / "gold" / "wolf-flanks.md").write_text("x", encoding="utf-8")
    (content / "wonders.toml").write_text(
        '[scenes]\n"camp:279938" = "A rack."\n"chapter:gold" = "A table."\n', encoding="utf-8"
    )
    assert book_art.art_ids(content) == {"wolf-flanks", "camp-279938"}
    art = tmp_path / "art"
    art.mkdir()
    for name in ("camp-279938", "chapter-gold", "wolf-flanks", "camp-1"):
        picture(art / f"{name}.jpg", (64, 36))
    done = book_art.install(art, tmp_path / "packs", ids=book_art.art_ids(content))
    assert done == ["camp-279938", "wolf-flanks"]
    folder = tmp_path / "packs" / book_art.ADDON / book_art.ART_DIR
    assert sorted(p.name for p in folder.iterdir()) == ["camp-279938.blp", "wolf-flanks.blp"]
