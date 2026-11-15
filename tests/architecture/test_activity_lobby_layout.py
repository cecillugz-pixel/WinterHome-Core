"""Prevent activity-lobby art/layout regressions without requiring the game client."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / 'src/modules/activity/client/MAC_Client.lua').read_text(encoding='utf-8')
STYLE = (ROOT / 'src/modules/mainline/client/MML_JournalStyle.lua').read_text(encoding='utf-8')


def segment(text, begin, end):
    return text.split(begin, 1)[1].split(end, 1)[0]


class ActivityLobbyTests(unittest.TestCase):
    def test_poster_has_equal_side_and_bottom_insets_and_button_overlays(self):
        found = re.search(r'local LOBBY=\{([^}]+)\}', SOURCE)
        self.assertIsNotNone(found)
        dims = dict((key, int(value)) for key, value in re.findall(r'(\w+)=(\d+)', found.group(1)))
        self.assertEqual((dims['w'], dims['h']), (1200, 597))
        self.assertEqual(dims['y'], 194)
        self.assertEqual(dims['x'], 1240-(dims['x']+dims['w']))
        # Event shell body offset is 80-181=-101 design px, height 710.
        self.assertEqual(dims['x'], 710-(dims['y']+dims['h']+80-181))
        # Original action button must be fully INSIDE the extended poster.
        self.assertEqual((dims['footerX'],dims['footerY'],dims['footerW'],dims['footerH']),
                         (1023,733,181,45))
        self.assertGreaterEqual(dims['footerX'],dims['x'])
        self.assertLessEqual(dims['footerX']+dims['footerW'],dims['x']+dims['w'])
        self.assertGreaterEqual(dims['footerY'],dims['y'])
        self.assertLessEqual(dims['footerY']+dims['footerH'],dims['y']+dims['h'])

    def test_banner_uses_real_poster_or_black_without_scene_fallback(self):
        lobby = segment(SOURCE, 'function MAC_ActivityWindow:drawLobby()',
                        'function MAC_ActivityWindow:drawCalendar(d)')
        self.assertIn('Style.cover(self,img,sx,sy,sw,sh,1)', lobby)
        self.assertIn('self:drawRect(sx,sy,sw,sh,1,.012,.012,.012)', lobby)
        self.assertNotIn('Mainline_Scene', lobby)
        self.assertLess(lobby.index('Style.cover('), lobby.index('Style.skin(self,"PosterFrame"'))
        self.assertNotIn('1200,554', lobby)

    def test_arrows_dots_and_click_targets_have_real_handlers(self):
        controls = segment(SOURCE, 'function MAC_ActivityWindow:createChildren()',
                           'function MAC_ActivityWindow:refreshHotspots()')
        refresh = segment(SOURCE, 'function MAC_ActivityWindow:refreshHotspots()',
                          'function MAC_ActivityWindow:bannerSlides()')
        events = segment(SOURCE, 'function MAC_ActivityWindow:onHotspot(button)',
                         'function MAC_ActivityWindow:close()')
        for action in ('banner_open', 'banner_prev', 'banner_next'):
            self.assertIn('"' + action + '"', controls)
            self.assertIn('"' + action + '"', events)
        self.assertIn('"banner_dot"', refresh)
        self.assertIn('"banner_dot"', events)
        self.assertIn('#slides>1', refresh)
        self.assertIn('self.bannerAt=clockMs()', events)
        self.assertIn('LOBBY.footerY', controls)


    def test_poster_border_uses_slim_dedicated_nine_slice_and_footer_has_single_skin(self):
        lobby = segment(SOURCE, 'function MAC_ActivityWindow:drawLobby()',
                        'function MAC_ActivityWindow:drawCalendar(d)')
        self.assertIn('Style.skin(self,"PosterFrame",sx,sy,sw,sh,self:sz(25),1)', lobby)
        self.assertNotIn('self:drawRectBorder(sx,sy,sw,sh', lobby)
        self.assertIn('drawActivityNavButton(self,bx,by,bw,bh,self.scale,hovered,', lobby)
        self.assertNotIn('self:drawRectBorder(bx,by,bw,bh', lobby)
        for piece in ('TL','TR','BL','BR','T','B','L','R'):
            texture = ROOT / 'assets/activity/42/textures/MewrenActivity' / ('PosterFrame_' + piece + '.png')
            self.assertTrue(texture.is_file(), texture)
        import struct
        import zlib
        png = (ROOT / 'assets/activity/42/textures/MewrenActivity/PosterFrame_C.png').read_bytes()
        self.assertEqual(png[:8], b'\x89PNG\r\n\x1a\n')
        width, height, depth, kind = struct.unpack('>IIBB', png[16:26])
        self.assertEqual((depth, kind), (8, 6))  # RGBA 8-bit
        cursor, chunks = 8, []
        while cursor + 12 <= len(png):
            length = struct.unpack('>I', png[cursor:cursor+4])[0]
            ctype = png[cursor+4:cursor+8]
            if ctype == b'IDAT':
                chunks.append(png[cursor+8:cursor+8+length])
            cursor += length + 12
            if ctype == b'IEND':
                break
        raw = zlib.decompress(b''.join(chunks))
        stride = width * 4 + 1
        self.assertEqual(len(raw), height * stride)
        self.assertTrue(all(not any(raw[row * stride + 1:(row + 1) * stride])
                            for row in range(height)), 'poster frame center must be fully transparent')

    def test_rounded_frame_hides_colored_poster_in_all_four_corners(self):
        # A rectangular texture stencil cannot clip to a rounded border.
        # The four 9-slice corner assets must carry opaque antialiased cutouts
        # over the poster, while their interiors remain transparent.
        import struct
        import zlib

        def png_pixel(path, wanted_x, wanted_y):
            data = path.read_bytes()
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
            width, height, depth, kind = struct.unpack('>IIBB', data[16:26])
            self.assertEqual((width, height, depth, kind), (25, 25, 8, 6))
            chunks = []
            at = 8
            while at + 12 <= len(data):
                n = struct.unpack('>I', data[at:at+4])[0]
                typ = data[at+4:at+8]
                if typ == b'IDAT':
                    chunks.append(data[at+8:at+8+n])
                at += n + 12
                if typ == b'IEND':
                    break
            raw = zlib.decompress(b''.join(chunks))
            stride = width * 4
            pos = 0
            previous = [0] * stride
            for y in range(height):
                mode = raw[pos]
                row = list(raw[pos+1:pos+1+stride])
                pos += stride + 1
                self.assertIn(mode, (0, 1, 2, 3, 4))
                for i in range(stride):
                    a = row[i-4] if i >= 4 else 0
                    b = previous[i]
                    c = previous[i-4] if i >= 4 else 0
                    if mode == 1:
                        predictor = a
                    elif mode == 2:
                        predictor = b
                    elif mode == 3:
                        predictor = (a + b) // 2
                    elif mode == 4:
                        p = a + b - c
                        da, db, dc = abs(p-a), abs(p-b), abs(p-c)
                        predictor = a if da <= db and da <= dc else b if db <= dc else c
                    else:
                        predictor = 0
                    row[i] = (row[i] + predictor) & 255
                if y == wanted_y:
                    return tuple(row[wanted_x*4:wanted_x*4+4])
                previous = row
            self.fail('Requested pixel is outside the PNG')

        root = ROOT / 'assets/activity/42/textures/MewrenActivity'
        for corner, (x,y), expected_rgb in (
                ('TL', (0,0), (22,21,19)),
                ('TR', (24,0), (22,21,19)),
                ('BL', (0,24), (31,30,28)),
                ('BR', (24,24), (31,30,28))):
            path = root / ('PosterFrame_' + corner + '.png')
            self.assertEqual(png_pixel(path,x,y), expected_rgb + (255,))
            self.assertEqual(png_pixel(path,12,12)[3], 0,
                             'corner cutouts must not obscure the actual poster')

    def test_all_event_pages_keep_one_identical_header_image_geometry(self):
        shell = segment(STYLE, 'function S.shell(ui,title,byline)',
                        'function S.styleNav(ui,ids,width)')
        self.assertIn('ui.chromeKind=="activity" and ui.kind=="events"', shell)
        self.assertIn('S.header(ui,u,m)', shell)
        self.assertNotIn('compact.HeaderBottom', shell)
        self.assertNotIn('ui.section=="lobby"', shell)
        self.assertIn('m.HeaderBottom', shell)
        self.assertIn('if eventChrome then ui:setStencilRect(0,0,ui.width,m.HeaderBottom) end', shell)
        self.assertIn('Style.activityShellMetrics(scale)', SOURCE)
        self.assertIn('if not eventChrome then', shell)
        self.assertNotIn('S.fade(ui', shell)
        self.assertIn('ui:clearStencilRect()', shell)
        self.assertNotIn('if catalog then', shell)


if __name__ == '__main__':
    unittest.main()
