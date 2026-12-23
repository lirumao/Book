#!/usr/bin/env python3
"""Read-only Book state audit. Never prints private text or rewrites the source."""
import argparse
from collections import Counter
from datetime import date
from hashlib import sha256
import json
from pathlib import Path
import re

def integer(x):
    return type(x) is int

def calendar_day(x):
    try:
        return isinstance(x, str) and date.fromisoformat(x).isoformat() == x
    except ValueError:
        return False

def audit(state, storage=None):
    findings, daily, per_book, intervals = [], Counter(), Counter(), []
    def flag(code, path, certainty='definite'):
        findings.append({'code':code,'path':path,'certainty':certainty})
    if not isinstance(state,dict):
        flag('state_type','state')
        state={}
    if state.get('version') != 1: flag('state_version','version')
    books=state.get('books')
    if not isinstance(books,dict):
        flag('books_type','books')
        books={}
    for bid, book in sorted(books.items()):
        where='books/'+bid
        if not re.fullmatch('[0-9a-f]{64}',bid):
            flag('non_content_id',where,'review')
        elif storage is not None and isinstance(book,dict) and not book.get('hidden',False):
            file=storage/bid
            if not file.is_file() or file.is_symlink(): flag('original_missing',where)
            else:
                try:
                    with file.open('rb') as f:
                        digest=sha256()
                        for chunk in iter(lambda:f.read(1024*1024), b''): digest.update(chunk)
                    if digest.hexdigest()!=bid: flag('original_digest',where)
                except OSError: flag('original_unreadable',where)
        if not isinstance(book,dict):
            flag('book_type',where)
            continue
        size,pos=book.get('length'),book.get('pos')
        if not integer(size) or size<0: flag('book_length',where)
        if not integer(pos) or pos<0 or (integer(size) and pos>size):
            flag('book_position',where,'review' if book.get('epubIndexPending') else 'definite')
        for kind in ('marks','bookmarks'):
            records=book.get(kind,[])
            if not isinstance(records,list):
                flag('annotation_collection',where+'/'+kind)
                continue
            seen=set()
            for i,row in enumerate(records):
                loc=f'{where}/{kind}/{i}'
                if not isinstance(row,dict):
                    flag('annotation_type',loc)
                    continue
                identity=row.get('id')
                if kind=='marks':
                    a,b=row.get('a'),row.get('b')
                    if integer(a) and integer(b):
                        identity=(a,b)
                    if row.get('anchorPending') is True:
                        flag('anchor_unresolved',loc,'review')
                    elif not (integer(a) and integer(b) and 0<=a<b and (not integer(size) or b<=size)):
                        flag('anchor_bounds',loc,'review')
                    if not integer(row.get('color')) or not 0<=row['color']<=5:
                        flag('mark_color',loc)
                    if not isinstance(row.get('q'),str):
                        flag('mark_quote',loc)
                else:
                    typ, offset = row.get('kind'), row.get('offset')
                    if row.get('source') != bid:
                        flag('bookmark_source',loc)
                    if not integer(row.get('created')) or not 0<=row['created']<=253402300799999:
                        flag('bookmark_timestamp',loc)
                    if typ not in ('text','pdf') or ((typ=='pdf') != (book.get('type')=='pdf')):
                        flag('bookmark_kind',loc)
                    if not integer(offset) or offset<0 or (integer(size) and offset>=size):
                        flag('bookmark_bounds',loc,'review')
                    if typ=='text':
                        before,after=row.get('before'),row.get('after')
                        if not isinstance(before,str) or not isinstance(after,str) or not after:
                            flag('bookmark_context',loc,'review')
                        if ('section' in row or 'local' in row) and not (
                            isinstance(row.get('section'),str) and row['section'] and
                            integer(row.get('local')) and row['local']>=0):
                            flag('bookmark_section',loc,'review')
                    if isinstance(typ,str) and integer(offset):
                        identity=(typ,offset)
                if isinstance(identity,(tuple,str,int)):
                    if identity in seen: flag('annotation_duplicate',loc,'review')
                    seen.add(identity)
                if 'day' in row and not calendar_day(row['day']):
                    flag('annotation_date',loc)
    events=state.get('events')
    if not isinstance(events,list):
        flag('events_type','events')
        events=[]
    added, keys=0,set()
    for i,row in enumerate(events):
        at=f'events/{i}'
        if not isinstance(row,dict):
            flag('event_type',at)
            continue
        k,bid,ms,t,d,h=(row.get(x) for x in ('k','id','ms','t','day','hour'))
        if not isinstance(k,str) or not k: flag('event_key',at)
        elif k in keys: flag('event_duplicate_key',at,'review')
        else: keys.add(k)
        if not isinstance(bid,str) or bid not in books: flag('event_orphan',at,'review')
        if not integer(ms) or ms<=0: flag('event_duration',at)
        if not integer(t) or not 0<=t<=253402300799999: flag('event_timestamp',at)
        if not calendar_day(d): flag('event_day',at)
        if not integer(h) or not 0<=h<=23: flag('event_hour',at)
        a,b=row.get('a'),row.get('b')
        if not integer(a) or not integer(b) or not 0<=a<=b:
            flag('event_range',at)
        if integer(ms) and ms>3600000: flag('event_long_duration',at,'review')
        if integer(ms) and ms>0 and calendar_day(d):
            daily[d]+=ms
            if isinstance(bid,str): per_book[bid]+=ms
            added+=1
        if integer(ms) and ms>0 and integer(t) and 0<=t<=253402300799999:
            intervals.append((t,t+ms,i))
    boundary=-1
    for start,stop,i in sorted(intervals):
        if start<boundary: flag('event_wall_overlap',f'events/{i}','review')
        boundary=max(boundary,stop)
    return {'audit_version':1,'findings':findings,'duration_rows_included':added,
            'recorded_duration_ms':sum(daily.values()),'daily_ms':dict(sorted(daily.items())),
            'per_book_ms':dict(sorted(per_book.items()))}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('state',type=Path,help='Copied Book JSON state, not a full bundle')
    p.add_argument('--storage',type=Path,help='Optional original-file directory; verifies SHA-256')
    args=p.parse_args()
    try:
        payload=json.loads(args.state.read_text('utf-8'))
    except (OSError,UnicodeError,ValueError):
        print(json.dumps({'error':'state_unreadable_or_invalid_json'}))
        return 2
    print(json.dumps(audit(payload,args.storage),ensure_ascii=False,sort_keys=True))
    return 0
if __name__=='__main__':
    raise SystemExit(main())
