import unittest

from scripts.evaluate import score_case


class EvaluateTests(unittest.TestCase):
    def test_reworded_known_sentence_scores_without_quoting_catalog(self):
        result = score_case(
            [{"id": "us_ped_xing", "bbox": [.1, .2, .3, .4], "displaySentence": "这个标记提醒司机留意行人。"}],
            [{"id": "us_ped_xing", "bbox": [.1, .2, .3, .4]}],
        )
        self.assertEqual(result, {"validPredictions": 1, "matches": 1, "centerHits": 1, "iouAt50": 1})

    def test_novel_cases_require_center_in_annotated_region(self):
        candidates = [
            {"id": "live_1", "bbox": [.1, .2, .3, .4], "displaySentence": "这是一句新的文化解释。"},
            {"id": "live_2", "bbox": [.5, .6, .7, .8], "displaySentence": "小纸签上会写运势。"},
        ]
        target = [{"id": "live_*", "bbox": [.5, .6, .7, .8]}]
        self.assertEqual(score_case(candidates[:1], target)["matches"], 0)
        self.assertEqual(score_case(candidates, target)["matches"], 1)
