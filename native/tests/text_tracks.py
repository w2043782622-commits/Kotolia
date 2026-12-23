"""Exercise subtitle reuse with generated containers and text manifests."""
import json
from pathlib import Path
import subprocess
import tempfile

cli = Path(__file__).resolve().parents[1] / 'build/host/core/kotolia_cli'
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / 'media').mkdir()

    def call(op, error=None, **args):
        result = json.loads(subprocess.check_output([cli, root], input=json.dumps(dict(op=op, **args)).encode()))
        if error:
            assert result.get('errorCode') == error, (op, result)
        else:
            assert 'error' not in result, result
        return result

    srt = '1\n00:00:01,000 --> 00:00:02,400\nHello 你好\n\n'
    (root / 'sample.srt').write_text(srt)
    for ext, codec in [('mp4', 'mov_text'), ('mkv', 'srt'), ('mkv','ass')]:
        path = 'media/' + codec + '.' + ext
        subprocess.run(['ffmpeg', '-loglevel', 'error', '-f', 'lavfi', '-i', 'anullsrc=d=3',
                        '-i', root / 'sample.srt', '-c:a','aac','-c:s',codec,
                        '-metadata:s:s:0','language=zho', root / path], check=True)
        key = call('add', title=codec, path=path)['id']
        tracks = call('embeddedTracks', id=key)['tracks']
        assert tracks[0]['language'] == 'zh', tracks
        call('embeddedTracks', id=key, index=tracks[0]['index'])
        view = call('studio',id=key, target='zh-CN')
        assert view['playbackAction'] == 'none' and view['rows'][0]['text'] == 'Hello 你好', view
        assert call('studio',id=key,target='ja')['playbackAction'] == 'translate'
        call('reuseText',id=key,segments=[dict(content=srt)])
        assert len(call('studio',id=key)['runs']) == 1
        call('import',id=key,content=srt.replace('Hello 你好','manual version'))
        original = call('studio',id=key)['run']
        call('embeddedTracks',id=key,index=tracks[0]['index'])
        assert call('studio',id=key)['run']==original
        call('embeddedTracks',id=key,index=tracks[0]['index'],manualTrack=True)
        switched = call('studio',id=key)
        assert switched['run']==view['run'] and len(switched['runs'])==2
        # Going back and forth keeps both, and the run in use names the track it came from.
        for _ in range(2):
            assert call('studio',id=key,run=original)['rows'][0]['text']=='manual version'
            assert call('studio',id=key)['run']==original
            call('embeddedTracks',id=key,index=tracks[0]['index'],manualTrack=True)
            back = call('studio',id=key)
            chosen = next(run for run in back['runs'] if run['id']==back['run'])
            assert len(back['runs'])==2 and chosen['track']==str(tracks[0]['index']), chosen
        assert next(run for run in back['runs'] if run['id']==original)['track']==''
        # After A -> B -> A a late cached track and a late new rendition must both be ignored.
        manual = call('save', id=key, target='zh-CN', rows=[
            dict(start=1000, end=2400, text='Manual line', translation='已校对译文')])
        generation = manual['selectionGeneration']
        call('studio', id=key, run=back['run'])
        current = call('studio', id=key, run=manual['run'], translation=manual['translation'])
        assert current['selectionGeneration'] > generation
        assert current['rows'][0]['translation'] == '已校对译文'
        call('embeddedTracks', id=key, index=tracks[0]['index'], manualTrack=True,
             selectionGeneration=generation, error='invalid_version')
        delayed = [dict(content=srt.replace('Hello 你好', 'Delayed track'))]
        call('reuseText', id=key, language='en', segments=delayed, manualTrack=True,
             selectionGeneration=generation, error='invalid_version')
        unchanged = call('studio', id=key)
        for field in ('run', 'translation', 'selectionGeneration', 'runs', 'rows'):
            assert unchanged[field] == current[field], field
        call('reuseText', id=key, language='en', segments=delayed, manualTrack=True,
             selectionGeneration=current['selectionGeneration'])
        fresh = call('studio', id=key)
        assert len(fresh['runs']) == len(current['runs']) + 1 and fresh['rows'][0]['text'] == 'Delayed track'
        call('embeddedTracks', id=key, index=tracks[0]['index'], manualTrack=True,
             selectionGeneration=fresh['selectionGeneration'])
        assert call('studio', id=key)['run'] == back['run']
        recovered = call('studio', id=key, run=manual['run'], translation=manual['translation'])
        assert recovered['rows'] == current['rows']
    master = '#EXTM3U\n#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",LANGUAGE="ja",URI="ja.m3u8"\n'
    master += '#EXT-X-STREAM-INF:BANDWIDTH=123,SUBTITLES="s"\nvideo.m3u8\n'
    assert call('captionPlan',content=master)['tracks'][0]['url']=='ja.m3u8'
    key = call('add',url='https://video.example.org/clip.m3u8',title='HLS')['id']
    segments = [dict(content=f'WEBVTT\nX-TIMESTAMP-MAP=LOCAL:00:00:00.000,MPEGTS:{t}\n\n00:01.000 --> 00:02.500\n<i>声</i>\n',duration=5000) for t in (90000,540000)]
    call('reuseText',id=key,language='ja',segments=segments)
    view=call('studio',id=key,target='ja')
    assert view['runs'][0]['track']=='ja', view['runs']
    assert [row['start'] for row in view['rows']]==[1000,6000] and not view['needsTranslation'],view
    first = call('add', url='https://video.example.org/first.m3u8', title='First manual track')['id']
    assert call('studio', id=first)['selectionGeneration'] == 0
    call('reuseText', id=first, language='ja', segments=segments, manualTrack=True, selectionGeneration=0)
    assert call('studio', id=first)['selectionGeneration'] == 1
    print('Stale and current manual track selections passed')
    print('MP4/MKV, ASS, language, source protection and WebVTT timestamps passed')
    # One 4x2 white rectangle at (100, 200), followed by a clear display.
    import struct
    import base64
    def packet(second, kind, payload):
        return b'PG' + struct.pack('>IIBH',second*90000,0,kind,len(payload)) + payload
    canvas = struct.pack('>HHB',1280,720,0x10)
    display = canvas + bytes.fromhex('0000 80 00 00 01 0001 00 00 0064 00c8')
    clear = canvas + bytes.fromhex('0001 00 00 00 00')
    image = bytes.fromhex('0001 00 c0 000010 0004 0002 010101010000 010101010000')
    table = bytes.fromhex('0000 01 eb 80 80 ff')
    (root/'picture.sup').write_bytes(packet(1,0x16,display)+packet(1,0x14,table)+packet(1,0x15,image)+
         packet(1,0x80,b'')+packet(2,0x16,clear)+packet(2,0x80,b''))
    subprocess.run(['ffmpeg','-loglevel','error','-i',root/'media/srt.mkv','-f','sup','-i',root/'picture.sup',
                    '-map','0:a','-map','1:s','-c','copy',root/'media/picture.mkv'], check=True)
    key = call('add',title='bitmap',path='media/picture.mkv')['id']
    info = call('embeddedTracks',id=key)['tracks'][0]
    assert info['picture'] == 1
    result = call('embeddedTracks',id=key,index=info['index'])
    row = result['pictures'][0]
    assert row['end']-row['start']==1000 and row['width']==1280, row
    rect = row['images'][0]
    assert rect['x']==100 and rect['y']==200 and base64.b64decode(rect['png']).startswith(b'\x89PNG')
    assert not call('studio',id=key)['runs']
    print('PGS image, display timing, positioning and no text persistence passed')
