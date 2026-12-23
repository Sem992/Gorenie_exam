import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

class QuestionBankTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.questions = json.loads((ROOT / 'data/questions.json').read_text(encoding='utf-8'))

    def test_unique_ids(self):
        ids = [q['id'] for q in self.questions]
        self.assertEqual(len(ids), len(set(ids)))

    def test_all_six_topics_represented(self):
        self.assertEqual(len({q['topic'] for q in self.questions}), 6)

    def test_supported_question_types(self):
        self.assertEqual({q['type'] for q in self.questions}, {'single','multi','term','matching'})

    def test_single_and_multi_answers_are_valid(self):
        for q in self.questions:
            if q['type'] in ('single','multi'):
                self.assertEqual(len(q['options']), 4, q['id'])
                self.assertTrue(q['correct'], q['id'])
                self.assertTrue(all(0 <= i < 4 for i in q['correct']), q['id'])
                self.assertEqual(len(q['correct']), len(set(q['correct'])), q['id'])
                if q['type'] == 'single':
                    self.assertEqual(len(q['correct']), 1, q['id'])
                else:
                    self.assertGreaterEqual(len(q['correct']), 2, q['id'])

    def test_terms_have_accepted_variants(self):
        for q in self.questions:
            if q['type'] == 'term':
                self.assertTrue(q['accepted'], q['id'])

    def test_matching_pairs_are_unambiguous(self):
        for q in self.questions:
            if q['type'] == 'matching':
                self.assertGreaterEqual(len(q['pairs']), 2, q['id'])
                rights = [p['right'] for p in q['pairs']]
                self.assertEqual(len(rights), len(set(rights)), q['id'])

    def test_every_question_has_source_and_explanation(self):
        for q in self.questions:
            self.assertTrue(q['source'].strip(), q['id'])
            self.assertTrue(q['explanation'].strip(), q['id'])

if __name__ == '__main__':
    unittest.main()

class ProductionBankTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.questions = json.loads((ROOT / 'data/questions.json').read_text(encoding='utf-8'))

    def test_exact_1000_distribution(self):
        from collections import Counter
        counts = Counter(q['type'] for q in self.questions)
        self.assertEqual(len(self.questions), 1000)
        self.assertEqual(counts, {'single': 450, 'multi': 250, 'term': 200, 'matching': 100})

    def test_generated_questions_have_nonempty_source_context(self):
        generated = [q for q in self.questions if q['id'].startswith('q')]
        self.assertGreaterEqual(len(generated), 950)
        self.assertTrue(all(len(q['q']) >= 25 and len(q['explanation']) >= 30 and q['source'] for q in generated))

    def test_matching_questions_have_unique_pairs(self):
        matching = [q for q in self.questions if q['type'] == 'matching']
        for q in matching:
            self.assertGreaterEqual(len(q['pairs']), 3)
            self.assertEqual(len({p['left'] for p in q['pairs']}), len(q['pairs']))
            self.assertEqual(len({p['right'] for p in q['pairs']}), len(q['pairs']))
