"""Verify a universal Tamareeni APK against its local source assets. No device test."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--apk', type=Path, required=True)
    p.add_argument('--android-sdk', type=Path, required=True)
    p.add_argument('--reports', type=Path, required=True)
    p.add_argument('--manifest', type=Path, required=True)
    p.add_argument('--test-log', type=Path, required=True)
    p.add_argument('--analyze-log', type=Path, required=True)
    p.add_argument('--certificate', default='164db56bf95b361cee30f2aad32e00e46b0dce8da65ba88aaa4fb2ea567b8add')
    args = p.parse_args()
    source = Path(__file__).resolve().parent.parent
    tools = args.android_sdk / 'build-tools/36.0.0'
    args.reports.mkdir(parents=True, exist_ok=True)
    def run(command, name):
        completed = subprocess.run([str(a) for a in command], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        text = completed.stdout.decode('utf-8', errors='replace')
        (args.reports / name).write_text(text, encoding='utf-8')
        if completed.returncode:
            raise RuntimeError(f'{name}: {text[-1000:]}')
        return text
    version = re.search(r'^version: (\S+)\+(\d+)', (source/'pubspec.yaml').read_text(encoding='utf-8'), re.M)
    name, code = version.groups()
    abis = {'arm64-v8a', 'armeabi-v7a', 'x86_64'}
    with zipfile.ZipFile(args.apk) as z:
        assert z.testzip() is None
        assert len(z.namelist()) == len(set(z.namelist()))
        libs = [n for n in z.namelist() if n.startswith('lib/') and n.endswith('.so')]
        assert {n.split('/')[1] for n in libs} == abis
        assert len(libs) >= 12
        if int(code)>=10:
            jni_provenance=json.loads((source/'android/prebuilt-jni/provenance.json').read_text(encoding='utf-8'))
            assert jni_provenance['version']=='1.2.1' and jni_provenance['sourceLockMatchesVerifiedRelease']
            for item in jni_provenance['files']:
                assert hashlib.sha256(z.read('lib/'+item['path'])).hexdigest()==item['sha256'],item['path']
        for abi in abis:
            for lib in ['libapp.so','libflutter.so','libsqlite3.so','libdartjni.so']:
                assert f'lib/{abi}/{lib}' in libs
            binary = z.read(f'lib/{abi}/libapp.so')
            markers = ['completedSides','rightConfirmed','leftConfirmed','https://com.yaser.tamareeni','p5dCqF7wWUw']
            if int(code) >= 7:
                markers += ['basedOnFingerprint', 'loadRevision', '/tasks', '/loads', '/music', 'TamareeniMusic', 'gymStart', f'{name} ({code})']
            if int(code) >= 8:
                markers += ['nutrition_intake','nutrition_occurrence','nutrition_settings','resolvedWeekly','/nutrition','mixingWaterMl']
                client_config=json.loads((source/'config/client.local.json').read_text(encoding='utf-8'))
                markers += [client_config['SUPABASE_URL'], client_config['SUPABASE_PUBLISHABLE_KEY'], 'app_backups']
                if int(code)<9:
                    markers += ['com.yaser.tamareeni://auth-callback']
                assert client_config['SUPABASE_PUBLISHABLE_KEY'].startswith('sb_publishable_')
            if int(code)>=9:
                markers += ['archive_commit','archive_outbox','archive_meta','tamareeni-archive',client_config['TAMAREENI_OWNER_EMAIL']]
            if int(code)>=10:
                markers += ['machines_dumbbells_v2','equipmentProfile','equipmentInstance','/equipment','machine_hip_thrust','cable_external_rotation']
            for marker in markers:
                assert marker.encode() in binary or marker.encode('utf-16le') in binary, (abi, 'missing application marker', markers.index(marker))
        native = json.loads(z.read('assets/flutter_assets/NativeAssetsManifest.json'))
        assert set(native['native-assets']) == {'android_arm','android_arm64','android_x64'}
        checked_assets = []
        for folder in ['assets/posters','assets/fonts']+(['assets/editorial','assets/data'] if int(code)>=8 else []):
            for file in sorted((source/folder).iterdir()):
                if file.is_file():
                    path = file.relative_to(source).as_posix()
                    assert z.read('assets/flutter_assets/'+path) == file.read_bytes(), path
                    checked_assets.append(path)
        assert not any('assets/anatomy/' in n for n in z.namelist())
        if int(code) >= 7:
            dex = b''.join(z.read(n) for n in z.namelist() if re.fullmatch(r'classes\d*\.dex', n))
            assert b'startLockTask' in dex and b'stopLockTask' in dex
            if int(code)>=8:
                assert b'NutritionScheduler' in dex and b'setExactAndAllowWhileIdle' in dex
            if int(code)>=9:
                assert b'ArchiveAccess' in dex and b'BackgroundWorker' in dex and b'privacyLock' in dex
        shaders=[n for n in z.namelist() if 'packages/liquid_glass_easy/' in n and n.endswith('.frag')]
        assert len(shaders)>=8, shaders
        assert 'liquid_glass_easy: 5.2.0' in (source/'pubspec.yaml').read_text(encoding='utf-8')
    java = Path(os.environ['JAVA_HOME'])/'bin/java.exe'
    signature = run([java, '-jar', tools/'lib/apksigner.jar', 'verify','--verbose','--print-certs',args.apk], 'universal-signature.txt')
    assert args.certificate in signature and 'Android Debug' not in signature
    badging = run([tools/'aapt.exe','dump','badging',args.apk], 'universal-badging.txt')
    for expected in ["name='com.yaser.tamareeni'", f"versionName='{name}'", f"versionCode='{code}'", "sdkVersion:'26'", "targetSdkVersion:'36'", "launchable-activity: name='com.yaser.tamareeni.MainActivity'"]:
        assert expected in badging, expected
    assert 'application-debuggable' not in badging
    for abi in abis:
        assert "'"+abi+"'" in badging
    permissions = run([tools/'aapt.exe','dump','permissions',args.apk], 'universal-permissions.txt')
    assert 'android.permission.INTERNET' in permissions
    if int(code)>=8:
        assert 'android.permission.SCHEDULE_EXACT_ALARM' in permissions
        assert 'android.permission.USE_EXACT_ALARM' not in permissions
    for permission in ['MANAGE_EXTERNAL_STORAGE','READ_EXTERNAL_STORAGE','WRITE_EXTERNAL_STORAGE']:
        assert 'android.permission.'+permission not in permissions
    manifest = run([tools/'aapt.exe','dump','xmltree',args.apk,'AndroidManifest.xml'], 'universal-android-manifest.txt')
    assert any('android:allowBackup' in line and line.strip().endswith('0x0') for line in manifest.splitlines())
    assert 'android:dataExtractionRules' in manifest and 'android:fullBackupContent' in manifest
    if int(code)>=8:
        assert 'auth-callback' in manifest and 'flutter_deeplinking_enabled' in manifest
    run([tools/'zipalign.exe','-c','-P','16','-v','4',args.apk], 'universal-zipalign.txt')
    run([sys.executable,source/'tool/check_apk.py',args.apk], 'universal-elf.json')
    test_log = args.test_log.read_text(encoding='utf-8',errors='replace')
    count = re.search(r'\+(\d+): All tests passed!', test_log)
    assert count, 'No successful test result in supplied log'
    assert 'No issues found!' in args.analyze_log.read_text(encoding='utf-8',errors='replace')
    release = {'app':'تماريني','applicationId':'com.yaser.tamareeni','versionName':name,'versionCode':int(code),
        'packaging':'Flutter release universal APK, compiled together for all three targets',
        'certificateSha256':args.certificate,'files':[{'file':args.apk.name,'abis':sorted(abis),
        'bytes':args.apk.stat().st_size,'MiB':round(args.apk.stat().st_size/1048576,2),
        'sha256':hashlib.sha256(args.apk.read_bytes()).hexdigest(),'minSdk':26,'targetSdk':36,
        'signatureVerified':True,'static16KBChecked':True,'androidInstallAndRuntimeTested':False}],
        'bundledAssetsVerifiedByteForByte':checked_assets,'unitAndWidgetTests':int(count.group(1)),
        'liquidGlassEasy':'5.2.0',
        'publisherTutorialVideos':len(re.findall(r"^  '[^']+': ExerciseVideo\(", (source/'lib/features/video/video_catalog.dart').read_text(encoding='utf-8'), re.M)),
        'offlinePreviewPhotos':len(list((source/'assets/posters').glob('*.jpg'))),
        'machineTemplate':'machines_dumbbells_v2' if int(code)>=10 else None,
        'newOfflineTwoPhotoGuides':13 if int(code)>=10 else 0,
        'offlineSupportedCalfVectorGuide':int(code)>=10,
        'jniMatchesVerifiedPreviousRelease':int(code)>=10,
        'videoPlayback':'Official YouTube embeds; Internet required after user action','staticAnalysis':'No issues found: dart analyze . --fatal-infos','androidRuntime':'Pending runtime verification; see TEST_REPORT_AR.md',
        'screenshots':'Actual Flutter test engine renders; not Android phone screenshots'}
    args.manifest.write_text(json.dumps(release,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps(release,ensure_ascii=False,indent=2))


if __name__ == '__main__':
    main()
