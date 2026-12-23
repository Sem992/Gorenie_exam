#!/usr/bin/env python3
"""Build deterministic Supabase seed SQL from the reviewed local question bank."""
import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
IDS={
'Горение газов':'600fe7ca-0a35-5a6f-aa0e-8b0ffaaec532',
'Горение жидкостей':'550fbad9-880f-56eb-996d-63e53ed2490e',
'Горение твёрдых материалов':'9b36ad01-0037-5f47-b4e4-d6fbbaf9a19f',
'Взрывы техногенных веществ':'5e442089-7421-5a50-881d-b27b2f06d6b1',
'Разновидности взрывов':'c745e753-d79c-50a7-bbf5-bad5240b0287',
'Основные параметры взрыва':'c2aff91f-35aa-56c4-9a68-22d83c2ac154'}

def lit(s): return "'"+str(s).replace("'","''")+"'"
def js(v): return lit(json.dumps(v,ensure_ascii=False,separators=(',',':')))+'::jsonb'
q=json.loads((ROOT/'data/questions.json').read_text(encoding='utf-8'))
lines=['-- GORENIE EXAM: complete 1000-question bank. Safe to re-run (UPSERT by question ID).','begin;']
TOPICS=[('600fe7ca-0a35-5a6f-aa0e-8b0ffaaec532','gas-combustion','Горение газов',1),('550fbad9-880f-56eb-996d-63e53ed2490e','liquid-combustion','Горение жидкостей',2),('9b36ad01-0037-5f47-b4e4-d6fbbaf9a19f','solid-combustion','Горение твёрдых материалов',3),('5e442089-7421-5a50-881d-b27b2f06d6b1','technogenic-explosions','Взрывы техногенных веществ',4),('c745e753-d79c-50a7-bbf5-bad5240b0287','explosion-types','Разновидности взрывов',5),('c2aff91f-35aa-56c4-9a68-22d83c2ac154','explosion-parameters','Основные параметры взрыва',6)]
for tid,slug,title,order in TOPICS:
 lines.append('insert into public.gorenie_topics(id,slug,title,sort_order) values('+', '.join([lit(tid)+'::uuid',lit(slug),lit(title),str(order)])+') on conflict(id) do update set slug=excluded.slug,title=excluded.title,sort_order=excluded.sort_order;')
for x in q:
 topic=lit(IDS[x['topic']])+'::uuid'
 opts=js(x.get('options')) if x['type'] in ('single','multi') else 'null'
 correct=js(x.get('accepted',[])) if x['type']=='term' else js(x.get('correct',[]))
 accepted='array['+', '.join(lit(a) for a in x.get('accepted',[]))+']::text[]' if x.get('accepted') else "'{}'::text[]"
 pairs=js(x.get('pairs')) if x['type']=='matching' else 'null'
 page='null'
 # Preserve source reference as authored, while source_page remains optional.
 lines.append('insert into public.gorenie_questions(id,topic_id,question_text,question_type,options,correct_answer,accepted_answers,matching_pairs,explanation,source_lecture,is_published) values('+', '.join([lit(x['id']),topic,lit(x['q']),lit(x['type']),opts,correct,accepted,pairs,lit(x['explanation']),lit(x['source']), 'true'])+') on conflict(id) do update set topic_id=excluded.topic_id,question_text=excluded.question_text,question_type=excluded.question_type,options=excluded.options,correct_answer=excluded.correct_answer,accepted_answers=excluded.accepted_answers,matching_pairs=excluded.matching_pairs,explanation=excluded.explanation,source_lecture=excluded.source_lecture,is_published=true;')
lines.append('commit;')
(ROOT/'supabase/seed.sql').write_text('\n'.join(lines)+'\n',encoding='utf-8')
print(f'Wrote seed for {len(q)} questions ({(ROOT/"supabase/seed.sql").stat().st_size:,} bytes)')
