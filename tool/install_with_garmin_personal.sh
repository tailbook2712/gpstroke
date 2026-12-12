#!/bin/sh
# 自分の iPhone に、Garmin から同期するタブ（Personal API）付きのアプリを入れる（#184）
#
#   tool/install_with_garmin_personal.sh               つないでいる iPhone（1 台だけのとき）に入れる
#   tool/install_with_garmin_personal.sh "<端末の名前>"  入れる iPhone を名前で指定する
#
# リリース版をビルドしてから、Xcode の devicectl で入れる。アプリを消さずに入れ替えるので、
# 端末の設定や許可はそのまま残る（flutter install は入れる前に古いアプリを消すため使わない）。
# 入れたあとは Mac から外して、ふつうのアプリとして使える。起動は端末で行う。
#
# Personal API は本人のデータだけに使えるもので、このビルドは配らない。
# キーは macOS のキーチェーン（サービス名 gpstroke-garmin-personal-api）から読み、
# ファイルにもコマンドの履歴にも残さない。キーを入れ直すときは次を実行する：
#   read -rs "k?キーを貼り付けて Enter: " && security add-generic-password -U -a "$USER" -s gpstroke-garmin-personal-api -w "$k"; unset k
#
# 注意：このビルドのあと、ios/Flutter/Generated.xcconfig（Git の対象外）にキーが残る。
# 配るビルドは flutter build ipa で作ること（作り直されてキーは消える）。
# Xcode から直接アーカイブすると、キーが入ったままになる
set -e
cd "$(dirname "$0")/.."

KEY=$(security find-generic-password -s gpstroke-garmin-personal-api -w 2>/dev/null) || {
  echo "キーチェーンに Garmin のキーがありません（サービス名 gpstroke-garmin-personal-api）" >&2
  exit 1
}

# 入れる iPhone：指定が無ければ、いまつながっている iPhone（1 台だけのとき）を選ぶ
DEVICE="$1"
if [ -z "$DEVICE" ]; then
  LIST=$(mktemp)
  trap 'rm -f "$LIST"' EXIT
  xcrun devicectl list devices --json-output "$LIST" >/dev/null
  DEVICE=$(/usr/bin/python3 - "$LIST" <<'EOF'
import json, sys
devices = json.load(open(sys.argv[1])).get('result', {}).get('devices', [])
connected = [d for d in devices
             if d.get('hardwareProperties', {}).get('platform') == 'iOS'
             and d.get('connectionProperties', {}).get('tunnelState') == 'connected']
if len(connected) == 1:
    print(connected[0]['identifier'])
elif not connected:
    sys.exit('つながっている iPhone が見つかりません。ケーブルでつなぎ、ロックを解除してください')
else:
    names = '、'.join(d.get('deviceProperties', {}).get('name', '?') for d in connected)
    sys.exit(f'iPhone が複数つながっています（{names}）。名前を指定してください')
EOF
  )
fi

flutter build ios --release --dart-define=GARMIN_PERSONAL_API_KEY="$KEY"
xcrun devicectl device install app --device "$DEVICE" build/ios/iphoneos/Runner.app
echo "入れました。iPhone でアプリを開いてください"
