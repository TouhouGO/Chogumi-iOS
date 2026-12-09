#!/usr/bin/env python3
"""在临时 iPhone 模拟器通过登录按钮、系统 URL 与圈子标签重放分页和换号。"""
import argparse
import json
import os
import shutil
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = 'io.github.touhougo.chogumi'


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def topic(key, title):
    return {'id': key, 'title': title, 'createdAt': 1700000000, 'updatedAt': 1700000100,
            'creator': {'id': 11, 'username': 'author', 'nickname': '作者'},
            'group': {'id': 1, 'name': 'fixture', 'title': '测试小组', 'members': 10}}


class Fixture(ThreadingHTTPServer):
    def __init__(self):
        super().__init__(('127.0.0.1', 0), Handler)
        self.pages = []
        self.directory_reads = 0
        self.blog_reads = 0
        self.lock = threading.Lock()
        self.pending = threading.Event()
        self.release = threading.Event()
        self.delivered = threading.Event()

    def response(self, path, query, owner, credential):
        offset = int(query.get('offset', [0])[0])
        if path == '/v0/me' or (path.startswith(('/v0/users/fixture_', '/p1/users/fixture_')) and path.count('/') == 3):
            return 200, {'id': 102 if owner == 'b' else 101, 'username': 'fixture_' + owner,
                         'nickname': '测试账号 ' + owner.upper()}
        if path == '/p1/users/fixture_a/blogs':
            with self.lock:
                self.blog_reads += 1
            return 200, {'data': [], 'total': 0}
        if path == '/p1/groups' and query.get('mode') == ['all']:
            with self.lock:
                self.directory_reads += 1
                if self.directory_reads == 1:
                    return 503, {}
            return 200, {'data': [], 'total': 0}
        if path in ('/p1/blocklist', '/p1/timeline'):
            return 200, []
        if path == '/p1/groups/-/topics':
            with self.lock:
                self.pages.append((owner, offset))
                attempt = self.pages.count((owner, offset))
            if owner == 'guest':
                key, title = (900, '游客首页话题') if offset < 40 else (940, '游客继续加载后的话题')
                return 200, {'data': [topic(key, title)], 'total': 41}
            if owner == 'b':
                return 200, {'data': [topic(1099, '乙账号第一页')], 'total': 1}
            if offset == 0 and credential == 'returnA':
                return 200, {'data': [topic(1100, '甲账号重新进入后的首页')], 'total': 1}
            if offset == 0 and attempt == 1:
                return 200, {'data': [], 'total': 41}
            if offset == 20 and attempt == 1:
                return 503, {}
            titles = {20: '甲账号第二页', 40: '甲账号第三页', 0: '过期的甲账号刷新'}
            return 200, {'data': [topic(1000 + offset, titles[offset])], 'total': 41}
        return 200, {'data': [], 'total': 0}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        credential = self.headers.get('Authorization', '').removeprefix('Bearer ')
        owner = {'entryA': 'a', 'renewA': 'a', 'returnA': 'a', 'entryB': 'b', 'renewB': 'b'}.get(credential, 'guest')
        query = parse_qs(url.query)
        status, body = self.server.response(url.path, query, owner, credential)
        held_response = url.path == '/p1/groups/-/topics' and credential == 'renewA' and query.get('offset', ['0']) == ['0']
        if held_response:
            self.server.pending.set()
            if not self.server.release.wait(150):
                status, body = 500, {}

        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass  # 换号取消旧页请求后，传输允许主动断开。
        finally:
            if held_response:
                self.server.delivered.set()

    def log_message(self, *_):
        pass


def elements(tree):
    for node in tree:
        yield node
        yield from elements(node.get('children', []))


class Phone:
    def __init__(self, udid, axe, evidence):
        self.udid, self.axe, self.evidence = udid, axe, evidence

    def sim(self, action, *args, **kwargs):
        return run('xcrun', 'simctl', action, self.udid, *args, **kwargs)

    def ax(self, action, *args):
        timeout = 7 if action == 'describe-ui' else 35
        return run(self.axe, action, '--udid', self.udid, *args, capture_output=True, timeout=timeout).stdout

    def find(self, label, *, kind=None, contains=False, absent=False):
        deadline = time.monotonic() + 35
        tree = []
        last_error = None
        while time.monotonic() < deadline:
            try:
                tree = json.loads(self.ax('describe-ui'))
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
                last_error = getattr(error, 'stderr', None) or str(error)
                time.sleep(0.4)
                continue
            nodes = list(elements(tree))
            if any('在“Chogumi”中打开' in str(n.get('AXLabel')) or 'Open in “Chogumi”' in str(n.get('AXLabel')) for n in nodes):
                confirm = next((n for n in nodes if n.get('type') == 'Button' and n.get('AXLabel') in ('打开', 'Open')), None)
                if confirm:
                    self.ax('tap', '--label', confirm['AXLabel'], '--tap-style', 'physical')
                    time.sleep(0.4)
                    continue
            for node in nodes:
                text = node.get('AXLabel') or node.get('AXValue') or ''
                if (label in str(text) if contains else text == label) and (not kind or node['type'] == kind):
                    if not absent:
                        return node['frame']
                    break
            else:
                if absent:
                    return
            time.sleep(0.15)
        (self.evidence / 'last-ui.json').write_text(json.dumps(tree, ensure_ascii=False))
        raise AssertionError(f'无障碍树未达到预期 {label=} {absent=} {last_error=}')

    def tap(self, label, kind='Button', fraction=0.5):
        frame = self.find(label, kind=kind)
        if fraction == 0.5:
            self.ax('tap', '--label', label, '--tap-style', 'physical')
            return
        x = frame['x'] + frame['width'] * fraction
        y = frame['y'] + frame['height'] / 2
        self.ax('tap', '-x', str(x), '-y', str(y), '--tap-style', 'physical')

    def login(self, credential):
        self.sim('openurl', 'chogumi://login')
        self.tap('其他方式')
        self.tap('Access Token')
        self.tap('粘贴 bgm.tv Access Token', 'TextField')
        self.ax('type', credential)
        self.tap('验证并登录')
        self.find('收起登录面板', absent=True)

    def capture(self, name):
        self.sim('io', 'screenshot', str(self.evidence / (name + '.png')), capture_output=True)

    def check_guest_pagination(self, fixture):
        self.tap('圈子', kind='RadioButton')
        self.find('游客首页话题', contains=True)
        self.find('继续加载', kind='Button')
        with fixture.lock:
            assert fixture.pages == [('guest', 0), ('guest', 20)], fixture.pages
        self.capture('guest-duplicate-page')
        self.tap('继续加载')
        self.find('游客继续加载后的话题', contains=True)
        with fixture.lock:
            assert fixture.pages == [('guest', 0), ('guest', 20), ('guest', 40)], fixture.pages

    def exercise(self, fixture):
        guest_pages = [('guest', 0), ('guest', 20), ('guest', 40)]
        self.check_guest_pagination(fixture)
        self.sim('openurl', 'chogumi://login')
        first = self.find('登录 bgm.tv 账号', kind='Button')
        self.tap('其他方式')
        option = self.find('Access Token', kind='Button')
        main = self.find('登录 bgm.tv 账号', kind='Button')
        assert option['y'] + option['height'] <= main['y'], (option, main)
        self.capture('login-menu')
        self.tap('收起')
        closed = self.find('登录 bgm.tv 账号', kind='Button')
        assert all(abs(first[k] - closed[k]) <= 1 for k in ('x', 'y')), (first, closed)
        self.tap('其他方式')
        self.tap('登录 bgm.tv 账号', fraction=0.2)
        self.find('邮箱地址', kind='TextField')
        self.tap('收起登录面板')
        self.tap('返回')
        self.login('entryA')
        self.tap('圈子', kind='RadioButton')
        self.tap('继续加载')
        self.tap('重试加载更多')
        self.find('甲账号第三页', contains=True)
        self.capture('circle-paging')
        self.login('renewA')
        self.find('甲账号第三页', contains=True)
        with fixture.lock:
            assert fixture.pages == guest_pages + [('a', 0), ('a', 20), ('a', 20), ('a', 40)], fixture.pages
        page = self.find('甲账号第三页', contains=True)
        x = page['x'] + page['width'] / 2
        height = self.find('Chogumi', kind='Application')['height']
        self.ax('swipe', '--start-x', str(x), '--start-y', str(height * 0.26),
                '--end-x', str(x), '--end-y', str(height * 0.80), '--duration', '0.6')
        assert fixture.pending.wait(8), '下拉刷新应挂起甲账号请求'
        self.login('entryB')
        self.find('乙账号第一页', contains=True)
        fixture.release.set()
        assert fixture.delivered.wait(5), '旧请求确实已由夹具放行'
        self.find('甲账号', contains=True, absent=True)
        self.find('乙账号第一页', contains=True)
        self.capture('circle-account-b')
        with fixture.lock:
            assert fixture.pages == guest_pages + [('a', 0), ('a', 20), ('a', 20), ('a', 40), ('a', 0), ('b', 0)], fixture.pages
            print('圈子请求', fixture.pages)
        self.tap('浏览全部小组')
        failure = self.find('服务端暂时不可用', kind='StaticText')
        self.tap('重试')
        empty = self.find('暂无小组列表', kind='StaticText')
        screen = self.find('Chogumi', kind='Application')
        for stage in (failure, empty):
            assert 0.30 < stage['y'] / screen['height'] < 0.78, (stage, screen)
        assert fixture.directory_reads == 2, fixture.directory_reads
        self.capture('all-groups-empty')
        self.login('renewB')
        self.find('暂无小组列表', kind='StaticText')
        assert fixture.directory_reads == 2, '同账号续期应保留已加载的二级页'
        self.login('returnA')
        self.find('甲账号重新进入后的首页', contains=True)
        self.find('暂无小组列表', absent=True)
        self.tap('探索', kind='RadioButton')
        self.tap('打开个人面板')
        self.tap('个人日志')
        self.find('还没有发布日志', kind='StaticText')
        assert fixture.blog_reads == 1, fixture.blog_reads
        self.capture('blogs-empty')
        with fixture.lock:
            assert fixture.pages == guest_pages + [('a', 0), ('a', 20), ('a', 20), ('a', 40), ('a', 0), ('b', 0), ('a', 0)], fixture.pages
        self.check_message_reauthentication()

    def check_message_reauthentication(self):
        self.sim('openurl', 'chogumi://open')
        self.tap('打开个人面板')
        self.tap('通知与短信')
        self.tap('短信', kind=None)
        self.find('写新短信', kind='Button')
        self.find('用账号密码登录', kind='Button')
        self.login('renewA')
        self.find('写新短信', kind='Button')
        self.find('用账号密码登录', kind='Button')
        self.capture('messages-after-renewal')


def build_fixture(udid, derived_data, log):
    # 文件由 git 选取，因此忽略的本机 OAuth 配置与已有构建不会进入模拟器。
    with tempfile.TemporaryDirectory(prefix='chogumi-entry-') as directory:
        checkout = Path(directory)
        files = subprocess.check_output(['git', '-C', ROOT, 'ls-files', '-z', '--cached', '--others', '--exclude-standard'])
        for relative in files.rstrip(b'\0').split(b'\0'):
            source = ROOT / os.fsdecode(relative)
            if source.is_file():
                target = checkout / source.relative_to(ROOT)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, target)
        container = checkout / 'Chogumi/App/AppContainer.swift'
        source = container.read_text()
        entry = 'static let shared = AppContainer()'
        if source.count(entry) != 1:
            raise RuntimeError('未找到唯一的应用装配入口，测试不能替换网络依赖')
        container.write_text(source.replace(entry, 'static let shared = AppContainer(networkTransportFactory: SimulatorEntryTransport())'))
        shutil.copy2(ROOT / 'tools/entry-tests/SimulatorEntryTransport.swift', container.with_name('SimulatorEntryTransport.swift'))
        run('xcodebuild', '-project', str(checkout / 'Chogumi.xcodeproj'), '-scheme', 'Chogumi',
            '-configuration', 'Debug', '-destination', f'platform=iOS Simulator,id={udid}',
            '-derivedDataPath', str(derived_data), '-jobs', '6', 'CODE_SIGNING_ALLOWED=NO',
            'OAUTH_CLIENT_ID=fixture', 'OAUTH_CLIENT_SECRET=fixture', 'build', stdout=log, stderr=log)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', required=True, help='例：com.apple.CoreSimulator.SimRuntime.iOS-26-5')
    parser.add_argument('--device-type', default='com.apple.CoreSimulator.SimDeviceType.iPhone-17e')
    parser.add_argument('--axe', default=shutil.which('axe'), required=not shutil.which('axe'))
    parser.add_argument('--evidence', type=Path, required=True)
    parser.add_argument('--derived-data', type=Path, default=Path('/tmp/chogumi-entry-dd'))
    args = parser.parse_args()
    args.evidence.mkdir(parents=True, exist_ok=True)
    udid = run('xcrun', 'simctl', 'create', 'Chogumi Entry Tests', args.device_type, args.runtime, capture_output=True).stdout.strip()
    phone = Phone(udid, args.axe, args.evidence)
    with Fixture() as fixture:
        threading.Thread(target=fixture.serve_forever, daemon=True).start()
        try:
            phone.sim('boot')
            with (args.evidence / 'build.log').open('w') as log:
                build_fixture(udid, args.derived_data, log)
            phone.sim('bootstatus', '-b')
            phone.sim('install', str(args.derived_data / 'Build/Products/Debug-iphonesimulator/Chogumi.app'))
            phone.sim('launch', BUNDLE, env={**os.environ, 'SIMCTL_CHILD_CHOGUMI_FIXTURE_PORT': str(fixture.server_port)})
            phone.exercise(fixture)
        finally:
            try:
                fixture.release.set()
                fixture.shutdown()
                (args.evidence / 'pages.json').write_text(json.dumps(fixture.pages))
            finally:
                run('xcrun', 'simctl', 'delete', udid)


if __name__ == '__main__':
    main()
