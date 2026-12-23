"""Exercise the portable library with disposable data and optional real models."""
import json
import subprocess
import sys
import tempfile
import time
import sqlite3
import shutil
from pathlib import Path

work = Path(__file__).resolve().parents[1]/'build'


def check_model_catalog(state):
    models = state['models']
    by_id = {m['id']: m for m in models}
    assert len(by_id) == len(models) == 8
    packs = {p['id']: p for p in state['modelPacks']}
    assert set(packs) == {'daily', 'dialogue'} and len(state['modelPacks']) == 2
    covered = set()
    for name, pack in packs.items():
        members = pack['members']
        categories = {m['category']: m['id'] for m in members}
        expected = {'vad', 'asr', 'translation'}
        if name == 'dialogue':
            expected.update(['diarization', 'separation'])
        assert set(categories) == expected and len(categories) == len(members)
        missing = 0
        for item in members:
            model = by_id[item['id']]
            assert all(model[key] == item[key] for key in ('name', 'category'))
            assert not model.get('unavailable') and all(
                a['verificationStatus'] == 'pinned' and a['mirrors'] for a in model['artifacts'])
            covered.add(model['id'])
            if not model['ready']:
                missing += sum(a['transferSizeBytes'] for a in model['artifacts'])
        assert pack['downloadBytes'] == missing
    optional = {f'qwen3.5-{size}-q4_k_m' for size in ('0.8b', '2b', '4b')}
    assert set(by_id) - covered == optional and not (optional & covered)
    for key in optional:
        item = by_id[key]
        assert item['category'] == 'translation' and not item['recommended']
        assert all(a['verificationStatus'] == 'pinned' for a in item['artifacts'])
    assert by_id['qwen3.5-4b-q4_k_m']['size'] > 2**31
    assert state['defaults']['offlineTranslationId'] == 'hy-mt3-1.8b-q4_k_m'
    assert [m['id'] for m in packs['daily']['members']] == [
        state['defaults'][key] for key in ('defaultVadId', 'offlineAsrId', 'offlineTranslationId')]
    assert packs['dialogue']['members'][-1] == packs['daily']['members'][-1]
    assert set(state['defaults'].values()) == covered
    separator, = (model for model in models if model['category'] == 'separation')
    assert separator['id'] == state['defaults']['separationId'] == 'convtasnet-sepclean-16k'
    assert separator['recommended'] is True
    assert separator['engine'] == 'onnxruntime' and separator['minEngineVersion'] == '1.22.0'
    assert separator['opset'] == 17 and separator['license'] == 'CC-BY-SA-4.0'
    notices = separator['notices']
    assert [n['author'] for n in notices] == ['welcomyou', 'Joris Cosentino', 'Vassil Panayotov et al.']
    assert [[item['name'] for item in n['licenses']] for n in notices] == [
        ['CC BY-SA 4.0'], ['CC BY-SA 3.0', 'CC BY-SA 4.0'], ['CC BY 4.0']]
    assert all(n['url'].startswith('https://') and all(
        item['url'].startswith('https://creativecommons.org/licenses/') for item in n['licenses']) for n in notices)
    assert separator['revision'] == 'da50e0fa7789356790994bc898290134fef5d42d'

    artifact, = separator['artifacts']
    assert artifact['artifactId'] == separator['id'] and artifact['role'] == 'speech_separation'
    assert artifact['archiveType'] == 'none' and artifact['verificationStatus'] == 'pinned'
    assert artifact['transferSizeBytes'] == artifact['installedSizeBytes'] == 20154131
    assert artifact['sha256'] == '22185d8e13bf5251c0eeab09e52099ac76c063cd9a5e5df1f5c242f535f6f151'
    filename = 'convtasnet_16k.onnx'
    assert artifact['requiredFiles'] == [filename]
    assert artifact['installedFiles'] == [
        {'path': filename, 'bytes': artifact['installedSizeBytes'], 'sha256': artifact['sha256']}
    ]
    mirror = artifact['mirrors'][0]
    assert mirror['url'] == (
        'https://huggingface.co/welcomyou/convtasnet-libri2mix-16k-onnx/resolve/'
        f"{separator['revision']}/{filename}"
    )


def check_retirement():
    manifest = json.loads((work.parent / 'resources/MODELS_MANIFEST.json').read_text())
    live = {m['id'] for m in manifest['models']}
    active_artifacts = {a['artifactId'] for m in manifest['models'] for a in m['artifacts']}
    retired = manifest['retiredModels']
    assert len(retired) == 5 and 'mossformer2-ss-16k-int8' in {m['id'] for m in retired}
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        def call(op, **args):
            request = json.dumps(dict(op=op, **args)).encode()
            return json.loads(subprocess.check_output([work/'host/core/kotolia_cli', root], input=request))
        assert {m['id'] for m in call('state')['models']} == live
        def fixture(path):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'fixture')
            return path
        preserved = [fixture(root/p) for p in ('media/recording.mp4', 'voices/example',
                     'incoming/sensevoice-int8-bundle.resume', 'models/unknown/test/data')]
        removed = []
        with sqlite3.connect(root/'kotolia.sqlite') as db:
            for index, m in enumerate(retired):
                key, rev = m['id'], m['revision']
                assert key not in live and not active_artifacts.intersection(m['incoming'])
                assert call('install', id=key).get('errorCode') == 'model_unknown'
                for part in [key, rev, *m['files'], *m['incoming']]:
                    assert part and not Path(part).is_absolute() and '..' not in Path(part).parts
                rel = f'models/{key}/{rev}'
                for suffix in ('', '.old', '.staging'):
                    removed.extend(fixture(root/(rel+suffix)/name) for name in m['files'])
                for item in m['incoming']:
                    removed.extend(fixture(root/'incoming'/(item+s)) for s in ('', '.resume'))
                preserved.append(fixture(root/rel/'unrelated.txt'))
                if index == 0:
                    rel = 'objects/12345678-1234-1234-1234-123456789abc'
                    removed.extend(fixture(root/'models'/rel/name) for name in m['files'])
                db.execute("INSERT INTO installed_models VALUES(?,?,'asr','test',?,0,'{}','ready',1)",
                           (key, rev, rel))
        assert call('migrate') == {} and call('migrate') == {}
        assert all(not path.exists() for path in removed)
        assert all(path.read_bytes() == b'fixture' for path in preserved)
        with sqlite3.connect(root/'kotolia.sqlite') as db:
            assert not db.execute('SELECT * FROM installed_models').fetchall()
        # A linked directory must never allow deletion outside a retired revision.
        m = retired[0]
        outside = fixture(root/'media'/m['files'][0])
        (root/'models'/m['id']/(m['revision']+'.old')).symlink_to(root/'media', target_is_directory=True)
        assert call('migrate') == {} and outside.read_bytes() == b'fixture'
    print('Retired model cleanup, preservation, symlink isolation and repeat migration passed')


def check_references(root, call, real):
    with tempfile.TemporaryDirectory() as outside:
        original = Path(outside)/'original.mp4'
        video = (Path(root)/'media/speech.mp4').read_bytes() if real else bytes(range(255))*500
        original.write_bytes(b'prefix'+video+b'outside')
        before = set((Path(root)/'media').glob('*'))
        def read(op, offset=6, **args):
            with original.open('rb') as src:
                command = [work/'host/core/kotolia_cli', root, str(src.fileno()), str(offset), str(len(video))]
                result = json.loads(subprocess.check_output(command, pass_fds=(src.fileno(),),
                    input=json.dumps(dict(op=op, **args)).encode()))
                assert src.tell()==0
                return result
        link = read('linkMedia', title='original.mp4', reference='first')
        key = dict(id=link['id'])
        call('position', position=1560, duration=7152, **key)
        assert read('checkReference', **key)=={}
        assert 'error' in read('checkReference', offset=0, **key)
        assert 'error' in read('linkMedia', offset=100, title='bad.mp4', reference='fail')
        assert set((Path(root)/'media').glob('*')) == before
        if real:
            args = dict(**key, model='sensevoice-small-int8')
            transcript = read('asr', **args)
            assert transcript['rows'] and read('asr', **args)['run']==transcript['run']
            watch = dict(**args, vodKey='link', windowCount=2, session='local-test',
                         llm='hy-mt3-1.8b-q4_k_m', contextLines=10)
            assert not read('watch', anchor=3500, windowEnd=7152, **watch)['cached']
            assert not read('watch', anchor=0, windowEnd=3500, **watch)['cached']
            assert read('watch', anchor=0, windowEnd=3500, **watch)['cached']
            assert all(row['translation'] for row in call('studio', **key)['rows'])
        else:
            call('import', content='1\n00:00:01,000 --> 00:00:02,000\nCaption\n', **key)
        original = original.rename(Path(outside)/'moved.mp4')
        linked = read('linkMedia', title='moved.mp4', reference='second')
        assert linked == dict(previous='first', **key)
        row, = [item for item in call('state')['media'] if item['id']==key['id']]
        assert row['position']==1560 and row['reference']=='second' and row['tracks']>0
        covers = Path(root)/"covers"
        covers.mkdir(exist_ok=True)
        for ext in [".time", ".jpg"]:
            (covers/(key["id"]+ext)).write_bytes(b"test")
        call('delete', **key)
        assert not list(covers.glob(key["id"]+".*"))
        assert original.read_bytes()==b'prefix'+video+b'outside'
        assert set((Path(root)/'media').glob('*'))==before
        print('Linked source, bounded reads, relink, captions and non-destructive removal passed', flush=True)

def check_bookmark_tree(root, call):
    def reject(op, code, **args):
        request = json.dumps(dict(op=op, **args)).encode()
        result = json.loads(subprocess.check_output([work/'host/core/kotolia_cli', root], input=request))
        assert result.get('errorCode') == code, result

    def folders():
        return {f['id']: f for f in call('state')['bookmarkFolders']}

    # Reproduce the flat schema with an existing assignment in the disposable library.
    assert not call('state')['bookmarkFolders'] and not call('state')['bookmarks']
    with sqlite3.connect(Path(root)/'kotolia.sqlite') as db:
        db.executescript("""
            PRAGMA foreign_keys=ON;
            PRAGMA user_version=1;
            DROP TABLE bookmark_membership;
            DROP TABLE bookmark_folders;
            CREATE TABLE bookmark_folders(id TEXT PRIMARY KEY,title TEXT NOT NULL UNIQUE COLLATE NOCASE);
            CREATE TABLE bookmark_membership(
                bookmark_id TEXT PRIMARY KEY REFERENCES browser_bookmarks(id) ON DELETE CASCADE,
                folder_id TEXT NOT NULL REFERENCES bookmark_folders(id) ON DELETE CASCADE);
            INSERT INTO bookmark_folders VALUES('old','收藏');
            INSERT INTO browser_bookmarks(id,url,title) VALUES('kept','https://example.org/kept','Kept');
            INSERT INTO bookmark_membership VALUES('kept','old');
        """)
    assert folders()['old'] == dict(id='old', title='收藏', parent='', path='收藏')
    assert call('state')['bookmarks'][0]['folder'] == 'old'
    outer = call('bookmarkFolder', title='Drama', parent='old')['id']
    inner = call('bookmarkFolder', title='Season', parent=outer)['id']
    leaf = call('bookmarkFolder', title='第四集', parent=inner)['id']
    call('bookmarkFolder', id=outer, title='剧集')
    assert folders()[leaf]['path'] == '收藏 / 剧集 / Season / 第四集'
    call('moveBookmarkFolder', id=outer, parent='')
    assert folders()[leaf]['path'] == '剧集 / Season / 第四集'
    call('moveBookmarkFolder', id=outer, parent='old')
    sibling = call('bookmarkFolder', title='Season', parent='old')['id']
    before = folders()
    reject('bookmarkFolder', 'folder_name_conflict', title=' season ', parent='old')
    reject('bookmarkFolder', 'folder_name_conflict', id=outer, title='Season')
    reject('moveBookmarkFolder', 'folder_name_conflict', id=inner, parent='old')
    reject('moveBookmarkFolder', 'folder_not_found', id=inner, parent='missing')
    reject('moveBookmarkFolder', 'bookmark_folder_cycle', id=outer, parent=leaf)
    reject('moveBookmarkFolder', 'bookmark_folder_cycle', id=outer, parent=outer)
    reject('bookmarkFolder', 'bookmark_folder_cycle', id=outer, parent=inner, title='Rejected')
    assert folders() == before
    call('moveBookmark', id='kept', folder=outer)
    call('saveBookmark', folder=leaf, url='https://example.org/deep', title='Deep')
    call('removeBookmarkFolder', id=outer)
    assert folders()[sibling]['path'] == '收藏 / Season'
    assert folders()[leaf]['path'] == '收藏 / Season (2) / 第四集'
    deep, kept = call('state')['bookmarks']
    assert kept['folder'] == 'old' and deep['folder'] == leaf
    call('removeBookmarkFolder', id='old')
    assert folders()[inner]['parent'] == '' and call('state')['bookmarks'][1]['folder'] == ''
    with sqlite3.connect(Path(root)/'kotolia.sqlite') as db:
        assert not db.execute("PRAGMA foreign_key_check").fetchall()
    for item in [deep, kept]:
        call('removeBookmark', id=item['id'])
    for key in [leaf, inner, sibling]:
        call('removeBookmarkFolder', id=key)
    assert not folders()
    print('Bookmark migration, moves, cycles and deletion with name conflicts passed')


def check_series(call):
    titles = ['灯塔 第01集 开端', '灯塔第2話.mkv', '灯塔 - EP.10.mp4',
              'River.S01E02.1080p.mkv', 'River s1e3', 'River S02E01',
              'Film 2026 2160p.mp4', 'Film 2026 2160p.mp4', 'Deep2.mp4', '第3集',
              '灯塔 Episode 11', '灯塔 第12话']
    assets = []

    def add(index):
        asset = call('add', title=titles[index], url=f'https://example.org/series/{index}.mp4')
        assets.append(asset)
        return asset

    def rows():
        state = {m['id']: m for m in call('state')['media']}
        return [state.get(asset['id']) for asset in assets]

    for i in range(10):
        add(i)
    items = rows()
    assert {m['seriesTitle'] for m in items[:3]} == {'灯塔'}
    assert len({m['seriesId'] for m in items[:3]}) == 1
    assert [m['episode'] for m in items[:6]] == [1, 2, 10, 2, 3, 1]
    assert items[3]['seriesId'] == items[4]['seriesId'] != items[5]['seriesId']
    assert items[3]['seriesTitle'] == 'River S01'
    assert all(m['seriesId'] == m['id'] and m['seriesTitle'] == m['title'] and
               m['episode'] == 1 for m in items[6:])
    folder = call('folder', title='Series test')
    call('moveMedia', folder=folder['id'], **assets[1])
    call('position', position=3210, duration=5000, **assets[1])
    call('favorite', **assets[0])
    call('favorite', **assets[6])
    add(10)
    items = rows()
    assert [i for i, m in enumerate(items) if m['favorite']] == [0, 1, 2, 6, 10]
    assert items[1]['position'] == 3210 and items[1]['folder'] == folder['id']
    assert all(items[i]['folder'] == folder['id'] for i in (0, 1, 2, 10))
    assert items[0]['position'] == 0
    call('favorite', **assets[1])
    assert [i for i, m in enumerate(rows()) if m['favorite']] == [6]
    call('favorite', **assets[2])
    call('delete', **assets[2])
    assert rows()[10]['favorite'] == 1
    for i, asset in enumerate(assets):
        if i != 2:
            call('delete', **asset)
    call('removeFolder', **folder)
    add(11)
    assert rows()[-1]['favorite'] == 0
    call('delete', **assets[-1])
    print('Series grouping, season separation, whole-series favorites and cleanup passed')


def check_manual_series(root, call):
    def reject(op, code, **args):
        request = json.dumps(dict(op=op, **args)).encode()
        result = json.loads(subprocess.check_output([work/'host/core/kotolia_cli', root], input=request))
        assert result.get('errorCode') == code, result

    def state():
        data = call('state')
        return ({m['id']: m for m in data['media']}, {s['id']: s for s in data['series']})

    def video(key, title):
        return call('add', title=title, url=f'https://example.org/manual/{key}.mp4')['id']

    a, b, c = video('a', 'Dawn EP.3'), video('b', 'Dawn EP.4'), video('c', 'Beach')
    original = state()[0][a]['seriesId']
    # Recreate the old, filename-derived schema. A one-time migration restores
    # series favorites and must never classify manually detached titles again.
    with sqlite3.connect(Path(root)/'kotolia.sqlite') as db:
        db.executescript('PRAGMA user_version=1; DROP TABLE native_episodes; DROP TABLE native_series; '
                         'CREATE TABLE native_series_favorites(series_id TEXT PRIMARY KEY);')
        db.execute('INSERT INTO native_series_favorites VALUES(?)', (original,))
    media, shows = state()
    assert shows[original]['favorite'] == media[b]['favorite'] == 1
    folder = call('folder', title='Drama')['id']
    show = call('series', title='  Sunrise ', folder=folder)['id']
    assert state()[1][show] == dict(id=show, title='Sunrise', folder=folder, coverId='', favorite=0)
    reject('series', 'series_name_conflict', title='sunrise')
    reject('series', 'invalid_series_name', title='   ')
    reject('series', 'invalid_episode', title='Incomplete', mediaIds=[a], episode=0)
    assert set(state()[1]) == {show, original}
    call('seriesFavorite', id=show)
    call('seriesAdd', id=show, mediaIds=[c, b], episode=3)
    media, shows = state()
    assert [media[m]['episode'] for m in (c, b)] == [3, 4]
    assert all(media[m]['favorite'] == 1 and media[m]['folder'] == folder for m in (c, b))
    reject('seriesAdd', 'episode_conflict', id=show, mediaIds=[a], episode=3)
    assert state()[0][a]['seriesId'] == original
    reject('seriesAdd', 'invalid_episode', id=show, mediaIds=[a, b], episode=9999)
    reject('seriesOrder', 'series_changed', id=show, mediaIds=[c, c])
    reject('seriesOrder', 'series_changed', id=show, mediaIds=[b])
    reject('seriesOrder', 'series_changed', id=show, mediaIds=[a, b])
    reject('series', 'invalid_series_cover', id=show, title='Rollback', coverId=a)
    assert state()[1][show]['title'] == 'Sunrise'
    call('series', id=show, title='Sun', coverId=b)
    call('seriesOrder', id=show, mediaIds=[b, c])
    call('seriesAdd', id=show, mediaIds=[c], episode=7)
    call('seriesAdd', id=show, mediaIds=[a])
    media, shows = state()
    assert [media[m]['episode'] for m in (b, c, a)] == [1, 7, 8]
    assert media[c]['coverId'] == shows[show]['coverId'] == b
    assert original not in shows
    d = video('d', 'Sun EP.9')
    other = video('duplicate', 'Sun EP.9')
    media, _ = state()
    assert media[d]['seriesId'] == show and media[other]['seriesId'] == other
    second = call('series', title='Another', mediaIds=[b], episode=9, coverId=b)['id']
    assert state()[1][show]['coverId'] == ''
    call('seriesDetach', id=b)
    media, shows = state()
    assert media[b]['seriesId'] == b and shows[second]['coverId'] == ''
    call('favorite', id=a)
    assert state()[1][show]['favorite'] == 0
    call('series', id=show, coverId=c)
    call('delete', id=c)
    assert state()[1][show]['coverId'] == ''
    call('seriesDissolve', id=show)
    media, shows = state()
    assert show not in shows and all(media[m]['seriesId'] == m for m in (a, b, d, other))
    assert media[a]['folder'] == media[d]['folder'] == folder
    call('seriesDissolve', id=second)
    for item in media:
        call('delete', id=item)
    call('removeFolder', id=folder)
    assert state() == ({}, {})
    print('Series migration, manual edits, cover fallback, ordering, rollback and detach passed')


def check_download_time(root, call):
    # The finish time belongs to the download, not to an earlier viewing or a later one.
    url = 'https://example.org/finish-time.mp4'
    key = call('add', url=url, title='Finish time')['id']
    def film():
        return next(m for m in call('state')['media'] if m['id'] == key)
    assert film()['downloadedAt'] == 0
    with sqlite3.connect(Path(root)/'kotolia.sqlite') as db:
        db.execute('UPDATE media_assets SET created_at=100 WHERE id=?', (key,))
    began = int(time.time())
    (Path(root)/'media').mkdir()
    (Path(root)/'media/finish-time.mp4').write_bytes(b'finish time')
    assert call('add', url=url, title='Finish time', path='media/finish-time.mp4', preview=True)['id'] == key
    assert began <= film()['downloadedAt'] <= time.time()
    with sqlite3.connect(Path(root)/'kotolia.sqlite') as db:
        db.execute('UPDATE native_downloads SET finished=200 WHERE media_id=?', (key,))
    call('position', id=key, position=1, duration=2)
    assert film()['downloadedAt'] == 200
    call('delete', id=key)
    (Path(root)/'media').rmdir()
    print('Download finish time passed')


def check_download_resume(models, sample, llm):
    # A new CLI process for every request simulates leaving the player.
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        (root / 'models').symlink_to(models.resolve())
        (root / 'media').mkdir()

        def call(op, source=None, **args):
            cmd = [work / 'host/core/kotolia_cli', root]
            if source:
                cmd.append(source)
            data = json.dumps(dict(op=op, **args)).encode()
            result = json.loads(subprocess.check_output(cmd, input=data, timeout=120))
            assert 'error' not in result, result
            return result

        url = 'https://example.org/resume.mp4'
        video = call('add', url=url, title='Resume', playOnly=True)
        args = dict(**video, session='fixture', model='sensevoice-small-int8', llm=llm,
                    vodKey='online', windowCount=2)
        timing = dict(windowEnds=[3500, 7152], rangeLength=sample.stat().st_size)
        call('listen', sample, format='mp4', anchor=0, windowEnd=3500, **timing, **args)
        old = call('studio', **video)
        assert old['rows'] and old['translation']
        assert old['captionRanges'][0]['start'] == 0 and old['captionRanges'][0]['end'] >= 3500
        lookup = dict(**video, run=old['run'])
        assert not call('resumePlan', **lookup, duration=7152)
        assert not call('resumePlan', **lookup, preview=False, **timing)
        assert not call('resumePlan', **lookup, preview=True, **dict(timing, windowEnds=[3000, 7152]))
        assert call('resumePlan', **lookup, preview=True, **timing)['fingerprint'] == args['vodKey']
        shutil.copy(sample, root / 'media/movie.mp4')
        assert call('add', url=url, title='Resume', path='media/movie.mp4', preview=True) == video
        assert not call('resumePlan', **lookup, duration=9000)
        plan = call('resumePlan', **lookup, duration=7152)
        assert plan['fromStream'] and plan['fingerprint'] == args['vodKey']
        assert plan['windows'][1] == {'anchor': 3500, 'end': 7152}
        assert call('watch', fromStream=True, anchor=0, windowEnd=3500, **args)['cached']
        assert not call('watch', fromStream=True, anchor=3500, windowEnd=7152, **args)['cached']
        new = call('studio', **video)
        assert new['captionRanges'][0]['end'] >= 7152
        assert new['run'] == old['run'] and new['translation'] == old['translation']
        assert new['rows'][:len(old['rows'])] == old['rows'] and not new['watch']
        print('Online caption and translation resume after download passed', flush=True)


def run(root, real=False):
    def call(op, **args):
        request = json.dumps(dict(op=op, **args))
        raw = subprocess.check_output([work/'host/core/kotolia_cli',root],input=request.encode())
        result = json.loads(raw)
        assert 'error' not in result, (op,result)
        return result
    state = call('state')
    assert state['faithfulPrompt'] == '请结合上下文，忠实传达原文的意思和语气，不增添或遗漏信息。语音转文字可能有误，请根据上下文合理推测原意。线索不足时不要猜测。'
    check_model_catalog(state)
    page = dict(page='https://example.org/watch/34', videoKey='34', playOnly=True, title='Demo S01E02')
    key = call('add', url='https://cdn.example.org/a.mp4?token=old', **page)['id']
    assert not any(m['id'] == key for m in call('state')['media'])
    call('played', id=key)
    call('captionPolicy', id=key, mode='off')
    call('position', id=key, position=1200, duration=2400)
    assert call('add', url='https://cdn.example.org/b.mp4?token=new', **page)['id'] == key
    stream = next(m for m in call('state')['streams'] if m['id'] == key)
    assert stream['playedOrder'] and stream['captionPolicy'] == 'off' and stream['position'] == 1200
    call('forgetPlayback', id=key)
    call('favorite', id=key)
    saved = next(m for m in call('state')['media'] if m['id'] == key)
    assert saved['addedOrder'] == stream['addedOrder'] > 0
    assert saved['favorite'] and not saved['playedOrder'] and saved['captionPolicy'] == 'off'
    call('played', id=key)
    call('clearPlayback')
    assert not next(m for m in call('state')['media'] if m['id'] == key)['playedOrder']
    call('delete', id=key)
    check_download_time(root, call)
    cn = call('state', preferCN=True)
    assert cn['modelPacks'] == state['modelPacks']
    for model, domestic in zip(state['models'], cn['models']):
        for source, routed in zip(model['artifacts'], domestic['artifacts']):
            mirrors = routed['mirrors']
            assert mirrors[0].get('region') == 'CN'
            assert mirrors == sorted(source['mirrors'], key=lambda x: x.get('region') != 'CN')
            urls = {item['url'] for item in mirrors}
            assert len(urls) == len(mirrors) >= 2 and all(url.startswith('https://') for url in urls)
            assert any('region' not in item for item in mirrors)
            assert {**routed, 'mirrors': source['mirrors']} == source
    assert call('state')['models'] == state['models']
    if real:
        with tempfile.TemporaryDirectory() as oldRoot:
            legacy=Path(oldRoot)
            vad=next(m for m in state['models'] if m['category']=='vad')
            obj='objects/12345678-1234-1234-1234-123456789abc'
            src=Path(root)/'models'/vad['id']/vad['revision']
            if src.exists():
                shutil.copytree(src,legacy/'models'/obj)
                with sqlite3.connect(legacy/'kotolia.sqlite') as db:
                    db.executescript((work.parent/'resources/v1.sql').read_text())
                    db.execute('pragma user_version=1')
                    db.execute("insert into media_assets(id,title,local_path,source_type) values('a','existing','media/a.mp4','imported')")
                    db.execute("insert into installed_models values(?,?,'vad',?,?,0,'{}','ready',1)",(vad['id'],vad['revision'],vad['engine'],obj))
                def old(op):
                    return json.loads(subprocess.check_output([work/'host/core/kotolia_cli',legacy],
                        input=json.dumps(dict(op=op)).encode()))
                assert old('migrate')['adopted']==1 and old('migrate')=={}
                assert old('state')['media'][0]['title']=='existing'
                assert next(m for m in old('state')['models'] if m['category']=='vad')['ready']
                print('Version 1 database and verified legacy model migration passed',flush=True)
        for model in state['models']:
            if not model['ready'] and model['id'] in ['sensevoice-small-int8','silero-vad-16k-2025','hy-mt3-1.8b-q4_k_m']:
                print('install',model['id'],flush=True)
                call('install',id=model['id'])
        check_references(root, call, True)
        media = call('add',title='Test',path='media/speech.mp4')
        assert call('studio', **media)['playbackAction'] == 'watch'
        track = call('asr',model='sensevoice-small-int8',**media)
        assert track['rows'] and track['playbackAction'] == 'translate'
        print(track['rows'][:2],flush=True)
        assert call('asr',model='sensevoice-small-int8',**media)['run']==track['run']
        assert call('asr',model='sensevoice-small-int8',vad=state['defaults']['defaultVadId'],
                    **media)['run']==track['run']
        bilingual=call('translate',run=track['run'],model='hy-mt3-1.8b-q4_k_m',**media)
        print(bilingual['rows'][:2],flush=True)
        assert all(row['translation'] for row in bilingual['rows']) and bilingual['playbackAction'] == 'none'
        args = dict(run=track['run'], model='hy-mt3-1.8b-q4_k_m', **media)
        assert not next(v for v in bilingual['versions'] if v['id']==bilingual['translation'])['metal']
        assert call('translate', translationBackend='cpu', **args)['translation'] == bilingual['translation']
        # A hardware change alone must preserve the selected translation.
        assert call('translate', translationBackend='vulkan', **args)['translation'] == bilingual['translation']
        fallback = call('translate', translationBackend='vulkan', mode='all', **args)
        version = next(v for v in fallback['versions'] if v['id'] == fallback['translation'])
        assert version['cpuFallback'] and version['requestedBackend'] == 'vulkan'
        assert fallback['translation'] != bilingual['translation']
        assert all(row['translation'] for row in fallback['rows'])
        assert call('translate', translationBackend='opencl', translation=fallback['translation'], **args)['translation'] == fallback['translation']
        preset = state['faithfulPrompt']
        custom = call('translate', translationPrompt=preset, **args)
        assert all(row['translation'] for row in custom['rows'])
        assert custom['translation'] != bilingual['translation']
        assert next(v for v in custom['versions'] if v['id']==custom['translation'])['customPrompt']
        assert call('translate', translationPrompt=preset, **args)['translation'] == custom['translation']
        assert call('translate', translationPrompt='', **args)['translation'] == bilingual['translation']
        with sqlite3.connect(Path(root)/'kotolia.sqlite') as db:
            version, = db.execute('SELECT prompt_version FROM translation_runs WHERE id=?',
                                  (bilingual['translation'],)).fetchone()
            assert version.endswith(':faithful2')
        stream=call("add",title="Stream",url="https://example.org/live")
        for format in ["ts","mp4","webm","flv"]:
            sample=work/("speech."+format)
            subprocess.run(["ffmpeg","-v","error","-y","-i",Path(root)/"media/speech.mp4",
                "-c:a","libopus" if format=="webm" else "copy",
                *(["-movflags","+faststart"] if format=="mp4" else []),sample],check=True)
            req=dict(op="listen",session="fixture",format=format,anchor=2500,model="sensevoice-small-int8",**stream)
            if format=="ts": req.update(llm='hy-mt3-1.8b-q4_k_m', translationPrompt=preset, translationBackend='metal')
            result=json.loads(subprocess.check_output([work/'host/core/kotolia_cli',root,sample],
                input=json.dumps(req).encode(),timeout=120))
            assert result.get("rows") and result["rows"][0]["start"]>=2500,result
            if format=="ts":
                assert result["rows"][0]["translation"] and result['versions'][0]['customPrompt']
                assert result['versions'][0]['cpuFallback'] and result['versions'][0]['requestedBackend'] == 'metal'
                req.update(vodKey="fixture-hls", windowCount=2, contextLines=10)
                for anchor, cached in [(20000, False), (0, False), (20000, True)]:
                    req.update(anchor=anchor)
                    window = json.loads(subprocess.check_output([work/'host/core/kotolia_cli',root,sample],
                        input=json.dumps(req).encode(),timeout=120))
                    assert window.get("cached") == cached, window
                timeline = call('studio', **stream)
                assert timeline['rows'][0]['start'] < 20000 <= timeline['rows'][-1]['start']
                assert len(timeline['rows']) == 2*len(result['rows'])
                assert all(r['translation'] for r in timeline['rows'])
                assert timeline['versions'][0]['status']=='done' and timeline['versions'][0]['contextLines']==10
            if format == 'mp4':
                check_download_resume(Path(root) / 'models', sample, 'hy-mt3-1.8b-q4_k_m')
                req.update(vodKey='ranged-file',rangeLength=sample.stat().st_size,windowCount=2)
                for anchor, end in [(3500,7152),(0,3500)]:
                    req.update(anchor=anchor,windowEnd=end)
                    out = json.loads(subprocess.check_output([work/'host/core/kotolia_cli',root,sample],
                        input=json.dumps(req).encode(),timeout=120))
                    assert out.get('cached') is False, out
                rows = call('studio', **stream)['rows']
                assert rows[0]['start'] < 3500 <= rows[-1]['start'] < 7152, rows
            print("stream passed",format,flush=True)
        watch = dict(**media, model='sensevoice-small-int8', llm='hy-mt3-1.8b-q4_k_m',
                     vodKey='local-video', windowCount=2, session='local-test', contextLines=10)
        assert not call('watch', anchor=3500, windowEnd=7152, **watch)['cached']
        partial = call('studio', **media)
        assert partial['watch'] and partial['rows'][0]['start'] >= 3500
        assert not call('watch', anchor=0, windowEnd=3500, **watch)['cached']
        assert call('watch', anchor=3500, windowEnd=7152, **watch)['cached']
        complete = call('studio', **media)
        assert complete['run'] == partial['run'] and not complete['watch']
        assert complete['rows'][0]['start'] < 3500 and all(r['translation'] for r in complete['rows'])
        # Manual ASR followed by playback upgrades the same timeline, including skipped windows.
        watch.update(vodKey='handoff', llm='')
        assert not call('watch', anchor=0, windowEnd=3500, **watch)['cached']
        source = call('studio', **media)
        assert source['playbackAction'] == 'watch' and source['rows']
        watch.update(llm='hy-mt3-1.8b-q4_k_m')
        assert not call('watch', anchor=3500, windowEnd=7152, **watch)['cached']
        assert call('studio', **media)['playbackAction'] == 'translate'
        assert not call('watch', anchor=0, windowEnd=3500, **watch)['cached']
        upgrade = call('studio', **media)
        assert upgrade['run'] == source['run'] and upgrade['rows'][0]['id'] == source['rows'][0]['id']
        assert upgrade['playbackAction'] == 'none' and upgrade['versions'][0]['status'] == 'done'
        assert len(upgrade['rows']) == len(complete['rows']) and all(r['translation'] for r in upgrade['rows'])
        replay = call('translate',run=upgrade['run'],model=watch['llm'], contextLines=10, **media)
        assert replay['translation'] == upgrade['translation']
        edited = call('save', rows=[dict(start=0,end=800,text='Hello',translation='手动译文'),
                                    dict(start=900,end=1800,text='Goodbye')], **media)
        filled = call('translate', run=edited['run'], seed=edited['translation'], model=watch['llm'], **media)
        assert filled['rows'][0]['translation'] == '手动译文' and filled['rows'][1]['translation']
        assert filled['translation'] != edited['translation'] and filled['playbackAction'] == 'none'
        monolingual = call('save', rows=[dict(start=0,end=800,text='你好。')], **media)
        assert not monolingual['needsTranslation'] and monolingual['playbackAction'] == 'none'
        assert call('studio', target='en', **media)['needsTranslation']
        bilingual = call('save', rows=[dict(start=0,end=800,text='你好。\nHello.')], **media)
        assert not bilingual['needsTranslation'] and not call('studio', target='en', **media)['needsTranslation']
        assert call('studio', target='ja', **media)['needsTranslation']
        mixed = call('save', rows=[dict(start=0,end=800,text='保留这句原文。'),
                                   dict(start=900,end=1600,text='Good morning.')], **media)
        translated = call('translate', run=mixed['run'], model=watch['llm'], foreignOnly=True, **media)
        assert translated['rows'][0]['translation'] == '保留这句原文。'
        assert translated['rows'][1]['translation'] and translated['playbackAction'] == 'none'
        assert call('export', mode='bilingual', **media)['content'].count('保留这句原文。') == 1
        print('Local playback seeks, partial resume and bilingual cache passed',flush=True)
        return
    check_references(root, call, False)
    media = call('add',title='Test 🎥',path='media/file.mp4')
    playlist = '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n' + ''.join(
        f'#EXTINF:5,\n{i}.m4s\n' for i in range(7))
    vod = call('playlist', online=True, windows=True, content=playlist+'#EXT-X-ENDLIST\n')
    assert [w['anchor'] for w in vod['windows']] == [0,15000,30000]
    assert all(w['parts'][0]['url']=='init.mp4' for w in vod['windows'])
    assert 'windows' not in call('playlist', online=True, windows=True, content=playlist)
    encrypted = ('#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:3\n#EXT-X-KEY:METHOD=AES-128,URI="a"\n'
                 '#EXTINF:15,\na.ts\n#EXT-X-KEY:METHOD=AES-128,URI="b",IV=0xA\n'
                 '#EXTINF:5,\nb.ts\n#EXT-X-KEY:METHOD=NONE\n#EXTINF:5,\nc.ts\n#EXT-X-ENDLIST\n')
    windows = call('playlist', online=True, windows=True, content=encrypted)['windows']
    assert [w['anchor'] for w in windows] == [0, 15000]
    assert [(p['key'], p['iv']) for w in windows for p in w['parts']] == [
        ('a', '0'*31+'3'), ('b', '0xA'), ('', '0'*31+'5')]
    for invalid, error in [(encrypted.split('#EXT-X-ENDLIST')[0], 'encrypted_live_subtitles'),
                           (encrypted.replace('METHOD=AES-128', 'METHOD=SAMPLE-AES'), 'core_failure')]:
        request = dict(op='playlist', online=True, windows=True, content=invalid)
        raw = subprocess.check_output([work/'host/core/kotolia_cli', root], input=json.dumps(request).encode())
        assert json.loads(raw)['errorCode'] == error
    plan = call('rangePlan', duration=63000, length=10000000, validator="fixture")
    assert plan['windows'] == [{'anchor':0,'end':30000},{'anchor':30000,'end':60000},{'anchor':60000,'end':63000}]
    # A separation request must never silently use a cached mixed transcript.
    for people, error in [(False, 'speaker identification'), (True, 'voice separation model')]:
        request = dict(op='asr', model='sensevoice-small-int8', speakers=people, separate=True, **media)
        raw = subprocess.check_output([work/'host/core/kotolia_cli', root], input=json.dumps(request).encode())
        assert error in json.loads(raw)['error']
    assert call('studio', **media)['runs'] == []
    call('position',position=1234,duration=5000,**media)
    call('favorite',**media)
    assert call('state')['media'][0]['position']==1234
    view=call('import',content='1\n00:00:01,255 --> 00:00:03,000\nGood morning\n\n',**media)
    for backend in ['invalid', 'unknown']:
        req = dict(op='translate', run=view['run'], model='hy-mt3-1.8b-q4_k_m', translationBackend=backend, **media)
        raw = subprocess.check_output([work/'host/core/kotolia_cli', root], input=json.dumps(req).encode())
        assert 'Unsupported' in json.loads(raw)['error']
    for prompt in ['字' * 342, 'a\0b']:
        req = dict(op='translate', run=view['run'], model='hy-mt3-1.8b-q4_k_m', translationPrompt=prompt, **media)
        raw = subprocess.check_output([work/'host/core/kotolia_cli', root], input=json.dumps(req).encode())
        assert 'prompt' in json.loads(raw)['error']
    assert not call('studio', **media)['versions']
    rows=view['rows']
    assert rows[0]['start']==1255
    rows[0].update(translation='早上好',speaker='甲')
    edited=call('save',rows=rows,offset=-255,**media)
    assert len(edited['runs'])==2
    assert '00:00:01,000 --> 00:00:02,745\n早上好\nGood morning' in call('export',**media)['content']
    assert 'Dialogue:' in call('export',format='ass',**media)['content']
    assert call('studio',run=view['run'],**media)['rows'][0]['translation']==''
    call('deleteTranslation',translation=edited['translation'],**media)
    assert not call('studio',run=edited['run'],**media)['versions']
    pair = [
        dict(start=16000, end=19000, text='Blue bag', speaker='甲', overlap=1, translation='蓝包'),
        dict(start=16000, end=19000, text='赤い傘', speaker='乙', overlap=1, translation='红伞'),
    ]
    together = call('save', rows=pair, **media)
    assert all(all(actual[k] == value for k, value in expected.items())
               for actual, expected in zip(together['rows'], pair))
    assert len(together['rows']) == 2
    srt = call('export', format='srt', **media)['content']
    assert srt.count('00:00:16,000 --> 00:00:19,000') == 2
    assert '蓝包\nBlue bag' in srt and '红伞\n赤い傘' in srt
    ass = call('export', format='ass', **media)['content']
    assert 'Dialogue: 0,' in ass and 'Dialogue: 1,' in ass
    call('delete',**media)
    assert not call('state')['media']
    check_series(call)
    check_manual_series(root, call)
    check_bookmark_tree(root, call)
    for op in ['visit','visit','bookmark']:
        call(op,url='https://example.org',title='Example')
    visit, = call('state')['history']
    assert 0 <= time.time() - visit['visited'] < 60
    call('clearHistory')
    assert not call('state')['history'] and call('state')['bookmarks']
    bookmark, = call('state')['bookmarks']
    assert bookmark['folder'] == ''
    reading = call('bookmarkFolder', title=' 待看 ')
    other = call('bookmarkFolder', title='临时')
    call('moveBookmark', id=bookmark['id'], folder=reading['id'])
    call('bookmarkFolder', title='资料', **reading)
    assert call('state')['bookmarks'][0]['folder'] == reading['id']
    assert dict(title='资料', path='资料', parent='', **reading) in call('state')['bookmarkFolders']
    assert not call('state')['folders']
    call('moveBookmark', id=bookmark['id'], folder=other['id'])
    call('removeBookmarkFolder', **other)
    assert call('state')['bookmarks'] == [bookmark]
    link = 'https://example.org/read'
    call('visit', url=link, title='Read')
    for _ in range(2):
        call('saveBookmark', url=link, title='Read', folder=reading['id'])
    added, original = call('state')['bookmarks']
    assert original == bookmark and added['folder'] == reading['id']
    call('renameBookmark', id=added['id'], name='  Reading shelf  ')
    call('visit', url=link, title='Updated site title')
    call('moveBookmark', id=added['id'], folder='')
    assert call('state')['bookmarks'][0]['title'] == 'Reading shelf'
    assert call('state')['bookmarks'][0]['folder'] == ''
    call('removeBookmark', id=added['id'])
    assert call('state')['bookmarks'] == [bookmark] and call('state')['history'][0]['url'] == link
    call('bookmark', url=bookmark['url'], title='Example')
    assert not call('state')['bookmarks']
    call('removeBookmarkFolder', **reading)
    signed='https://example.org/v.mp4?id=5&access_token=secret&X-Amz-Signature=secret#private'
    online=call('add',title=signed,url=signed)
    call('visit',title=signed,url=signed)
    data=call('state')
    assert data['media'][0]['url']=='https://example.org/v.mp4?id=5' and 'secret' not in str(data['history'])
    call('delete',**online)
    folder=Path(root)/'media'
    folder.mkdir()
    for name in ['a.mp4','b.mp4']:
        (folder/name).write_bytes(b'sample')
        call('add',title=name,path='media/'+name)
    assert len(call('state')['media'])==1 and not (folder/'b.mp4').exists()
    stream=call('add',url='https://example.org/show.m3u8',title='Show')
    first=call('folder',title='  纪录片  ')
    second=call('folder',title='待看')
    call('moveMedia',folder=first['id'],**stream)
    assert next(m for m in call('state')['media'] if m['id']==stream['id'])['folder']==first['id']
    call('moveMedia',folder='',**stream)
    assert not any(m['folder'] for m in call('state')['media'])
    call('folder',title='短片',**second)
    call('moveMedia',folder=second['id'],**stream)
    call('favorite',**stream)
    call('position',position=4250,duration=9000,**stream)
    track=call('import',content='1\n00:00:00,100 --> 00:00:01,000\nHello\n',**stream)
    call('renameMedia', name='  My show  ', **stream)
    (folder/'c.mp4').write_bytes(b'download')
    offline=call('add',url='https://example.org/show.m3u8',title='Show',path='media/c.mp4')
    assert offline==stream and call('studio',**offline)['run']==track['run']
    saved=call('state')['media'][0]
    assert saved['kind']=='downloaded' and saved['folder']==second['id']
    assert saved['title']=='My show' and saved['path']=='media/c.mp4'
    call('removeFolder',**second)
    state=call('state')
    assert state['folders']==[dict(title='纪录片',**first)]
    assert state['media'][0]==dict(saved,folder='') and saved['favorite']==1 and saved['position']==4250
    assert call('studio',**stream)['run']==track['run'] and (folder/'c.mp4').exists()
    series = call('series',title='Downloaded show',mediaIds=[offline['id']])
    saved = next(m for m in call('state')['media'] if m['id']==offline['id'])
    assert saved['seriesId']==series['id'] and saved['kind']=='downloaded' and saved['position']==4250
    call('seriesDissolve',**series)
    assert call('studio',**stream)['run']==track['run'] and (folder/'c.mp4').read_bytes()==b'download'
    task=dict(id='sample',url='https://example.org/show.m3u8',kind='hls',title='Show')
    call('task',status='downloading',**task)
    call('task',status='paused',bytes=42000,segments=3,count=19,**task)
    paused,=call('state')['tasks']
    assert (paused['downloaded_bytes'],paused['completed_segments'],paused['total_segments'])==(42000,3,19)
    call('task',status='completed',**task)
    assert not call('state')['tasks']
    print('Library, subtitles, versions, bookmarks and history passed')
check_retirement()
with tempfile.TemporaryDirectory() as tmp:
    run(tmp)
if len(sys.argv)>1:
    run(sys.argv[1],True)

def test_hls():
    with tempfile.TemporaryDirectory() as tmp:
        dest = Path(tmp)/'incoming'
        dest.mkdir()
        def call(op, **kw):
            args = json.dumps(dict(op=op, **kw)).encode()
            return json.loads(subprocess.check_output([work/'host/core/kotolia_cli',tmp],input=args))
        def track_starts(path):
            streams = json.loads(subprocess.check_output(['ffprobe','-v','error','-show_entries',
                'stream=codec_type,start_time','-of','json',path]))['streams']
            return {s['codec_type']: float(s['start_time']) for s in streams}
        base = '#EXTM3U\n#EXTINF:2,\n0.ts\n'
        assert 'error' in call('playlist',content=base)
        live = '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:42\n' + ''.join(
            f'#EXTINF:2,\n{i}.ts\n' for i in range(3))
        window = call('playlist',content=live,online=True,position=6000)
        assert window['live'] and window['anchor']==2000
        assert call('playlist',content=live,online=True,position=0)['anchor']==0
        assert [p['sequence'] for p in window['parts']]==[43,44]
        assert not call('playlist',content=live,online=True,after=44)['parts']
        assert 'error' in call('playlist',content=live,online=True,after=40)
        # The final refresh of a running live reader still needs raw segments.
        # A new playback of the same playlist should get seekable VOD windows.
        ended = live + '#EXTINF:2,\n3.ts\n#EXTINF:2,\n4.ts\n#EXT-X-ENDLIST\n'
        def closing_plan(after):
            return call('playlist',content=ended,online=True,windows=True,after=after,position=6000)
        tail = closing_plan(44)
        assert not tail['live'] and 'windows' not in tail, tail
        assert [p['sequence'] for p in tail['parts']] == [45, 46]
        assert not closing_plan(46)['parts']
        assert 'error' in closing_plan(40)
        assert [w['anchor'] for w in closing_plan(-1)['windows']] == [0]
        assert 'error' in call('playlist',content=base+'#EXT-X-KEY:METHOD=SAMPLE-AES\n#EXT-X-ENDLIST\n')
        for kind in ['mpegts','fmp4']:
            subprocess.run(['ffmpeg','-v','error','-i',work/'fixtures/clip.mp4','-c','copy',
                '-f','hls','-hls_time','1','-hls_segment_type',kind,'-hls_list_size','0','test.m3u8'],cwd=dest,check=True)
            plan = call('playlist',content=(dest/'test.m3u8').read_text())
            nested = kind == 'fmp4'
            if nested:
                (dest/'video.parts').mkdir()
                plan['nested'] = True
            for i, part in enumerate(plan['parts']):
                target = dest/'video.parts'/str(i) if nested else dest/f'video.{i}'
                (dest/part['url']).rename(target)
            result = call('merge',id='video',plan=plan)
            assert 'error' not in result,result
            saved = track_starts(dest/'video')
            assert set(saved) == {'video', 'audio'} and abs(min(saved.values())) < .002, saved
            subprocess.run(['ffmpeg','-v','error','-xerror','-i',dest/'video','-f','null','-'],check=True)
            if kind == 'mpegts':
                # A saved movie must use the same clock as preview captions, while
                # retaining the encoder's relative delay between audio and video.
                source = track_starts(dest/'video.0')
                delay = source['video'] - source['audio']
                assert abs(saved['video'] - saved['audio'] - delay) < .002, (source, saved)
                window = call('merge', id='video', plan=dict(plan, playbackWindow=True), preview=True)
                assert 'error' not in window, window
                preview = track_starts(dest/'video')
                assert abs(preview['video']) < .1 and preview == saved, (preview, saved)
                # Joining the same TS twice reproduces a new epoch with a reset clock.
                count = len(plan['parts'])
                for j in range(count):
                    shutil.copyfile(dest/f'video.{j}', dest/f'video.{j + count}')
                reset = dict(plan, parts=plan['parts']+[dict(x) for x in plan['parts']])
                reset['parts'][count]['boundary'] = True
                stitched = call('merge', id='video',plan=reset)
                assert 'error' not in stitched, stitched
                assert track_starts(dest/'video') == saved
                duration = subprocess.check_output(['ffprobe','-v','error','-select_streams','v:0',
                    '-show_entries','stream=duration','-of','csv=p=0',dest/'video'])
                assert abs(float(duration)-6) < .1, duration
                subprocess.run(['ffmpeg','-v','error','-xerror','-i',dest/'video','-f','null','-'],check=True)
        # The separate audio rendition starts before the video in these fixtures.
        for i, name in enumerate(['rest.ts', 'tone.ts']):
            shutil.copyfile(work/'fixtures'/name, dest/f'early.{i}')
        delay = track_starts(dest/'early.0')['video'] - track_starts(dest/'early.1')['audio']
        assert delay > 1
        early = dict(parts=[{}, {}], split=1, fragmented=False, audioFragmented=False)
        result = call('merge', id='early', plan=early)
        assert 'error' not in result, result
        starts = track_starts(dest/'early')
        assert abs(starts['audio']) < .002 and abs(starts['video'] - delay) < .002, starts
        fixture=work.parent/'tests/hls'
        master=call('playlist',content='#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="audio.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=100,AUDIO="a"\nvideo.m3u8\n')
        assert master['variants'][0]['audio']=='audio.m3u8'
        video,audio=[call('playlist',content=(fixture/(name+'.m3u8')).read_text()) for name in ['video','audio']]
        video.update(split=len(video['parts']),audioFragmented=True)
        video['parts']+=audio['parts']
        for i,part in enumerate(video['parts']):
            name=part['url']
            src=fixture/(name+'.bin' if name.endswith('mp4') else name)
            path=dest/f'split.{i}'
            if name.endswith('m4s'):
                key=bytes(range(16))
                part['key']='key'
                Path(str(path)+'.key').write_bytes(key)
                subprocess.run(['openssl','enc','-aes-128-cbc','-K',key.hex(),'-iv',part['iv'],'-in',src,'-out',path],check=True)
            else: shutil.copyfile(src,path)
        result=call('merge',id='split',plan=video)
        assert 'error' not in result,result
        tracks=subprocess.check_output(['ffprobe','-v','error','-show_entries','stream=codec_type','-of','csv=p=0',dest/'split'])
        assert sorted(tracks.splitlines())==[b'audio',b'video']
        subprocess.run(['ffmpeg','-v','error','-xerror','-i',dest/'split','-f','null','-'],check=True)
    print('HLS TS, fragmented MP4 and AES-128 split tracks passed')
test_hls()
