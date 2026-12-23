"""Serve only generated fixture fragments. Run after building the host CLI."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import http.client
import json
import subprocess
import tempfile
import time
from urllib.parse import urlsplit
import uuid

cli = Path(__file__).resolve().parents[1] / "build/host/core/kotolia_cli"

def run():
    with tempfile.TemporaryDirectory() as root, ThreadPoolExecutor(2) as pool:
        folder = Path(root)/'incoming'
        folder.mkdir()
        proc = subprocess.Popen([cli,root],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
        token,task=str(uuid.uuid4()),str(uuid.uuid4())
        def call(op,**kw):
            proc.stdin.write(json.dumps(dict(op=op,id=task,token=token,**kw))+'\n')
            proc.stdin.flush()
            result=json.loads(proc.stdout.readline())
            assert 'error' not in result,result
            return result
        def read(item,header=None):
            url=urlsplit(item)
            assert url.hostname=='127.0.0.1'
            conn=http.client.HTTPConnection(url.hostname,url.port,timeout=4)
            conn.request('GET',url.path,headers={'Range':header} if header else {})
            res=conn.getresponse()
            data=res.read()
            conn.close()
            return res.status,data
        try:
            plan=call('playlist',content='#EXTM3U\n#EXTINF:3,\na.ts\n#EXTINF:3,\nb.ts\n#EXT-X-DISCONTINUITY\n#EXTINF:3,\nc.ts\n#EXT-X-ENDLIST\n')
            url=call('previewOpen',plan=plan)['url']
            status,body=read(url)
            assert status==200 and b'#EXT-X-DISCONTINUITY' in body and b'c.ts' not in body
            assert read(url.replace(token,'bad'))[0]==404
            assert call('previewNext')['index']==0
            waiting=pool.submit(read,url.replace('index.m3u8','p2.ts'))
            time.sleep(.15)
            assert not waiting.done()
            captions=pool.submit(read,url.replace('index.m3u8','captions/p1.ts'))
            time.sleep(.15)
            assert not captions.done()
            for index,want in ((0,2),(2,1),(1,-1)):
                (folder/f'{task}.{index}').write_bytes(f'piece{index}'.encode())
                got=call('previewNext',done=index)
                assert got['index']==want,(index,want,got)
                assert got['playbackCount'] == (1 if want == 2 else 0), got
                if index == 2:
                    assert got['downloaded'] == [dict(start=0,end=3000),dict(start=6000,end=9000)]
            assert got['downloaded'] == [dict(start=0,end=9000)]
            assert waiting.result()==(200,b'piece2')
            assert captions.result()==(200,b'piece1')
            assert read(url.replace('index.m3u8','p0.ts'))==(200,b'piece0')
            call('previewClose')
            # A seek and sequential prefetch in the same batch must use distinct budgets.
            url=call('previewOpen',plan=plan)['url']
            waiting=pool.submit(read,url.replace('index.m3u8','p2.ts'))
            time.sleep(.15)
            mixed=call('previewNext',parallel=True)
            assert mixed['jobs']==[2,0,1] and mixed['playbackCount']==1, mixed
            call('previewClose')
            assert waiting.result()[0]==404
            # Six saved videos must not block a separate playback cache.
            sessions = [(str(uuid.uuid4()),str(uuid.uuid4())) for _ in range(7)]
            for index,(task,token) in enumerate(sessions):
                call('previewOpen', plan=plan, onDemand=index==6)
            assert call('previewNext',parallel=True)['idle']
            for task,token in sessions:
                call('previewClose')
            # A late seek overtakes background work. A busy tail is not a completed merge.
            parallel_plan=call('playlist',content='#EXTM3U\n'+''.join(f'#EXTINF:2,\n{i}.ts\n' for i in range(20))+'#EXT-X-ENDLIST\n')
            for limit, expected in [(0, 1), (1, 1), (4, 4), (16, 16), (99, 16)]:
                call('previewOpen', plan=parallel_plan)
                assert call('previewNext', parallel=True, connections=limit)['jobs'] == list(range(expected))
                call('previewClose')
            call('previewOpen',plan=parallel_plan)
            assert call('previewNext',parallel=True)['jobs']==list(range(6))
            call('previewClose')
            parallel_plan['parts'] = parallel_plan['parts'][:6]
            url=call('previewOpen',plan=parallel_plan)['url']
            assert call('previewNext',parallel=True,connections=3)['jobs']==[0,1,2]
            waiting=pool.submit(read,url.replace('index.m3u8','p5.ts'))
            time.sleep(.15)
            for done,expected in [(2,[5]),(5,[3]),(1,[4]),(0,[]),(4,[]),(3,[])]:
                (folder/f'{task}.{done}').write_bytes(f'piece{done}'.encode())
                batch=call('previewNext',parallel=True,connections=3,done=done)
                assert batch['jobs']==expected, batch
                assert batch['playbackCount']==(1 if expected==[5] else 0), batch
            assert waiting.result()==(200,b'piece5')
            assert batch['readyCount']==6 and batch['downloaded']==[dict(start=0,end=12000)]
            call('previewClose')
            # The player and the recognizer race for one live sequence. Refresh
            # the playlist without discarding a still-resident segment.
            def live_list(first):
                return ('#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:%d\n' % first +
                        ''.join('#EXTINF:2,\nremote%d.ts\n' % i for i in range(first, first+3)))
            live = call('playlist', content=live_list(14), inspectLive=True)
            url = call('previewOpen', onDemand=True, livePlans=[live])['url']
            staging = folder / (task + '.live')
            assert b'remote' not in read(url)[1]
            piece = url.replace('index.m3u8', 'v16.ts')
            first = pool.submit(read, piece)
            second = pool.submit(read, url.replace('index.m3u8', 'captions/v16.ts'))
            job = call('previewNext', wait=True)
            assert job['url'] == 'remote16.ts'
            staging.write_bytes(b'one download')
            assert call('previewNext', done=job['index'])['idle']
            assert first.result() == second.result() == (200, b'one download')
            time.sleep(1.05)
            refresh = pool.submit(read, url)
            job = call('previewNext', wait=True)
            assert job['manifest']
            staging.write_text(live_list(17))
            assert call('previewNext', done=job['index'])['idle']
            assert b'#EXT-X-MEDIA-SEQUENCE:17' in refresh.result()[1]
            backlog = read(url.replace('index.m3u8', 'captions/index.m3u8'))[1]
            assert b'#EXT-X-MEDIA-SEQUENCE:16' in backlog and b'v16.ts' in backlog
            assert read(piece) == (200, b'one download')
            assert read(url.replace('index.m3u8', 'v20.ts'))[0] == 404
            waiting = pool.submit(read, url.replace('index.m3u8', 'v19.ts'))
            assert call('previewNext', wait=True)['url'] == 'remote19.ts'
            call('previewClose')
            assert waiting.result()[0] == 404
            assert not staging.exists()
            # Separate renditions can use the same sequence number.
            url = call('previewOpen', onDemand=True, livePlans=[live,live])['url']
            assert b'audio.m3u8' in read(url)[1]
            audio = pool.submit(read, url.replace('index.m3u8', 'captions/a15.ts'))
            job = call('previewNext', wait=True)
            assert job['track'] == 1
            staging.write_bytes(b'audio')
            call('previewNext', done=job['index'])
            assert audio.result() == (200, b'audio')
            video = pool.submit(read, url.replace('index.m3u8', 'v15.ts'))
            job = call('previewNext', wait=True)
            assert job['track'] == 0
            staging.write_bytes(b'video')
            call('previewNext', done=job['index'])
            assert video.result() == (200, b'video')
            call('previewClose')
            # Encrypted TS: the player can still re-read a cached piece after
            # merge has removed transient key files.
            secret=bytes(range(16))
            playlist={'parts':[dict(sequence=1, duration=4000, key='fixture', iv='1')]}
            url=call('previewOpen',plan=playlist)['url']
            assert call('previewNext')['index']==0
            target=folder/(task+'.0')
            keyfile=folder/(task+'.0.key')
            keyfile.write_bytes(secret)
            target.write_bytes(subprocess.check_output(['openssl','enc','-aes-128-cbc','-K',secret.hex(),
                '-iv','0'*31+'1'],input=b'preview-body'))
            assert call('previewNext',done=0)['index']==-1
            keyfile.unlink()
            assert read(url.replace('index.m3u8','p0.ts'))==(200,b'preview-body')
            call('previewClose')
            block=1024*1024
            url=call('previewOpen',length=block*2+3,ext='mp4')['url']
            assert call('previewNext')['index']==0
            def cached(start, count):
                return call("previewRange", start=start, count=count, length=block*2+3)["ready"]
            assert not cached(0,1)
            waiting=pool.submit(read,url,'bytes=-3')
            time.sleep(.15)
            for index,want in ((0,2),(2,1),(1,-1)):
                if index == 1:
                    assert cached(0,block) and cached(2*block,3)
                    assert not cached(block-1,2) and not cached(block,block)
                (folder/f'{task}.block').write_bytes(bytes([index])*(3 if index==2 else block))
                got=call('previewNext',done=index)
                assert got['index']==want,(index,want,got)
                assert got['playbackCount'] == (1 if want == 2 else 0), got
            assert waiting.result()==(206,b'\x02'*3)
            assert cached(block-1,2) and not cached(2*block,4)
            assert not cached(-1,1) and not cached(0,0)
            assert read(url,'bytes=1048574-1048577')==(206,b'\x00\x00\x01\x01')
            assert read(url.replace('video.mp4','captions/video.mp4'),'bytes=-3')==(206,b'\x02'*3)
            assert read(url,'bytes=4000000-')[0]==416
            assert read(url)[1]==(folder/task).read_bytes()
            call('previewClose')
            options = dict(length=block*2+3, ext='mp4', source='https://example.org/test.mp4', validator='v1')
            call('previewOpen',**options)
            assert call('previewNext')['index']==0
            (folder/f'{task}.block').write_bytes(b'a'*block)
            assert call('previewNext',done=0)['cached']==block
            call('previewClose')
            url=call('previewOpen',**options)['url']
            assert call('previewNext')['index']==1
            assert read(url,'bytes=0-1')==(206,b'aa')
            call('previewClose')
            call('previewOpen',**dict(options,validator='v2'))
            assert call('previewNext')['index']==0
            assert (folder/task).stat().st_size==0
            call('previewClose')
            # Out-of-order ranges leave a sparse checkpoint. Never serve a hole.
            staging = folder/f'{task}.blocks'
            staging.mkdir()
            url = call('previewOpen', **options)['url']
            assert call('previewNext', parallel=True)['jobs'] == [0,1,2]
            for index, data in [(2,b'end'), (0,b'x'*block)]:
                chunk = staging/str(index)
                chunk.write_bytes(data)
                step = call('previewNext', done=index, parallel=True)
                assert not chunk.exists() and not step['jobs']
            assert step['cached'] == block+3 and not cached(block,1)
            assert read(url,'bytes=-3') == (206,b'end')
            call('previewClose')
            url = call('previewOpen', **options)['url']
            assert call('previewNext', parallel=True)['jobs'] == [1]
            (staging/'1').write_bytes(b'y'*block)
            step = call('previewNext', parallel=True, done=1)
            assert step['cached'] == 2*block+3 and step['readyCount']==3
            assert read(url)[1] == b'x'*block + b'y'*block + b'end'
            call('previewClose')
            def demand():
                for _ in range(80):
                    step = call('previewNext')
                    if not step['idle']:
                        return step['index']
                    time.sleep(.015)
                raise AssertionError("Expected a pending read")

            # A single producer handles two readers. No prefetch until save.
            task, token = str(uuid.uuid4()), str(uuid.uuid4())
            url = call('previewOpen', length=block * 3, ext='mp4', onDemand=True)['url']
            sub = url.replace('video.mp4', 'captions/video.mp4')
            assert call('previewNext')['idle']
            first = pool.submit(read, sub, 'bytes=1048576-1048578')
            assert demand() == 1
            second = pool.submit(read, url, 'bytes=1048580-1048582')
            (folder / f'{task}.block').write_bytes(b'b' * block)
            assert call('previewNext', done=1)['idle']
            assert first.result() == second.result() == (206, b'bbb')
            assert read(sub, 'bytes=1048576-1048581') == (206, b'bbbbbb')
            assert call('previewNext')['idle']
            assert (folder/task).stat().st_size == 0
            # An unrelated download can coexist without mixing bytes.
            original = (task, token)
            task, token = str(uuid.uuid4()), str(uuid.uuid4())
            other = call('previewOpen', length=3, ext='mp4')['url']
            assert call('previewNext')['index'] == 0
            (folder / f'{task}.block').write_bytes(b'XYZ')
            assert call('previewNext', done=0)['index'] == -1
            assert read(other) == (200, b'XYZ')
            assert read(url, 'bytes=1048576-1048578') == (206, b'bbb')
            call('previewClose')
            task, token = original
            assert call('previewNext', save=True)['index'] == 0
            (folder / f'{task}.block').write_bytes(b'a' * block)
            assert call('previewNext', done=0)['index'] == 2
            (folder / f'{task}.block').write_bytes(b'c' * block)
            assert call('previewNext', done=2)['index'] == -1
            assert (folder/task).read_bytes() == b'a'*block + b'b'*block + b'c'*block
            call('previewClose')

            task, token = str(uuid.uuid4()), str(uuid.uuid4())
            url = call('previewOpen', plan=plan, onDemand=True)['url']
            assert call('previewNext')['idle']
            video = url.replace('index.m3u8', 'p2.ts')
            first = pool.submit(read, video)
            second = pool.submit(read, url.replace('index.m3u8', 'captions/p2.ts'))
            assert demand() == 2
            (folder / f'{task}.2').write_bytes(b'shared')
            assert call('previewNext', done=2)['idle']
            assert first.result() == second.result() == (200, b'shared')
            assert call('previewNext', save=True)['index'] == 0
            for i, expected in ((0, 1), (1, -1)):
                (folder / f'{task}.{i}').write_bytes(b'piece')
                assert call('previewNext', done=i)['index'] == expected
            assert read(video) == (200, b'shared')
            call('previewClose')
            # Save can arrive while the first requested piece is still in flight.
            task, token = str(uuid.uuid4()), str(uuid.uuid4())
            url = call('previewOpen', plan=plan, onDemand=True)['url']
            first = pool.submit(read, url.replace('index.m3u8', 'p1.ts'))
            assert demand() == 1
            (folder / f'{task}.1').write_bytes(b'in-flight')
            step = call('previewNext', done=1, save=True, parallel=True, connections=3)
            assert step['jobs'] == [0, 2] and step['readyCount'] == 1
            assert first.result() == (200, b'in-flight')
            assert read(url.replace('index.m3u8', 'captions/p1.ts')) == (200, b'in-flight')
            for index in (2, 0):
                (folder / f'{task}.{index}').write_bytes(b'other')
                step = call('previewNext', done=index, save=True, parallel=True, connections=3)
                assert not step['jobs']
            assert step['readyCount'] == 3
            call('previewClose')
            # A bounded streaming cache may discard old blocks. Promotion must
            # refill only the missing block, never turn a hole into zero audio.
            task, token = str(uuid.uuid4()), str(uuid.uuid4())
            url = call('previewOpen', length=block * 25, ext='mp4', onDemand=True)['url']
            for i in range(25):
                piece = pool.submit(read, url, f'bytes={block*i}-{block*i}')
                for _ in range(4):
                    step = call('previewNext', wait=True)
                    if not step['idle']:
                        break
                assert step['index'] == i
                (folder / f'{task}.block').write_bytes(bytes([i+1])*block)
                step = call('previewNext', done=i)
                assert step['idle'] and step['cached'] <= 24 * block
                assert piece.result() == (206, bytes([i+1]))
            assert call('previewNext', save=True)['index'] == 0
            (folder / f'{task}.block').write_bytes(bytes([1])*block)
            assert call('previewNext', done=0)['index'] == -1
            assert read(url, 'bytes=1048575-1048576') == (206, bytes([1, 2]))
            call('previewClose')
            print('On-demand MP4 and HLS, concurrent readers, session isolation and download promotion passed')
            print('Loopback HLS, seek priority, reuse, range assembly and session isolation passed')
        finally:
            proc.stdin.close()
            proc.wait(timeout=5)
if __name__=='__main__':
    run()
