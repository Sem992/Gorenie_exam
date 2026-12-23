import json
import unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class SourceIndexTests(unittest.TestCase):
    def test_theory_index_contains_all_topics(self):
        rows=json.loads((ROOT/'data/theory.json').read_text(encoding='utf-8'))
        titles={x['title'] for x in rows}
        self.assertTrue(any('ЛЕКЦИЯ VIII' in x for x in titles))
        self.assertTrue(any('ЛEКЦИЯ IX' in x for x in titles))
        self.assertTrue(any('ЛЕКЦИЯ 10' in x for x in titles))
        self.assertTrue(any('ЛЕКЦИЯ 11' in x for x in titles))
        self.assertTrue(any('ЛЕКЦИЯ 12' in x for x in titles))
        self.assertTrue(any('ЛЕКЦИЯ 13' in x for x in titles))
        self.assertTrue(any('горение' in x.lower() for x in titles))
    def test_figures_exist(self):
        rows=json.loads((ROOT/'data/figures.json').read_text(encoding='utf-8'))
        self.assertGreaterEqual(len(rows),6)
        for row in rows:
            self.assertTrue((ROOT/row['image']).is_file(),row['image'])
    def test_sql_contains_rls_and_server_side_answer_rpc(self):
        sql='\n'.join((ROOT/'supabase/migrations'/name).read_text(encoding='utf-8') for name in ['202612230002_gorenie_isolated_schema.sql','202612230003_gorenie_security_and_leaderboard.sql']).lower()
        for needle in ['enable row level security','create policy','gorenie_submit_question_answer','gorenie_finish_exam_attempt','gorenie_leaderboard_public','gorenie_is_admin']:
            self.assertIn(needle,sql)
