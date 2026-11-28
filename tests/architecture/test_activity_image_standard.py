"""Guard the published activity poster dimensions against mismatched UI assets."""
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools'))
from check_activity_posters import inspect,SLOTS

class ActivityImageStandardTests(unittest.TestCase):
    def test_three_fixed_dimensions(self):
        self.assertEqual(SLOTS, {'image':(1200,597),'listImage':(324,96),'detailImage':(1168,165)})
        client=(ROOT/'src/modules/activity/client/MAC_Client.lua').read_text(encoding='utf-8')
        catalog=(ROOT/'src/modules/activity/client/MACE_CatalogPage.lua').read_text(encoding='utf-8')
        detail=(ROOT/'src/modules/activity/client/MACE_JournalPage.lua').read_text(encoding='utf-8')
        server=(ROOT/'src/modules/activity/server/MACE_Content.lua').read_text(encoding='utf-8')
        self.assertIn('w=1200,h=597',client)
        self.assertIn('PHOTO_W=324',catalog)
        self.assertIn('CARD_H,CARD_STEP=24,1152,96,109',catalog)
        self.assertIn('20,75,1168,165',detail)
        self.assertIn('"listImage","detailImage"',server)
        self.assertIn('if img and slide and not slide.artOnly',client)
    def test_sample_three_real_pngs(self):
        self.assertEqual(inspect(ROOT/'docs/examples/worldboss_2030'),(1,3))
    def test_rules_are_documented(self):
        standard=(ROOT/'docs/planning/ACTIVITY_IMAGE_STANDARD.md').read_text(encoding='utf-8')
        for size in ('1200 × 597','324 × 96','1168 × 165'):
            self.assertIn(size,standard)
        for token in ('`image`','`listImage`','`detailImage`','`artOnly`','categoryLabel.CN'):
            self.assertIn(token,standard)

if __name__=='__main__':unittest.main()
