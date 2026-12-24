# Clamshell Toggle

배터리 전원에서도 MacBook 클램쉘 사용을 제어하는 가벼운 macOS 메뉴 막대 앱입니다.

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)](https://support.apple.com/macos)
[![MIT License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Clamshell Toggle is a small native menu bar utility that switches macOS `disablesleep` with one click.

## 기능

- 메뉴 막대 왼쪽 클릭으로 즉시 ON/OFF
- `ON`: 열린 노트북 아이콘과 `sudo pmset -b disablesleep 1`
- `OFF`: 닫힌 노트북 아이콘과 `sudo pmset -b disablesleep 0`
- 오른쪽 클릭으로 현재 상태, 새로고침, 로그인 자동 실행, 권한 재설정, 종료
- Dock 아이콘이나 별도 창 없이 동작
- 외부 패키지와 런타임 의존성 없음

## 요구 사항

- macOS 13 Ventura 이상
- Xcode Command Line Tools
- 최초 권한 설정을 위한 macOS 관리자 계정

Command Line Tools가 없다면 다음 명령으로 설치할 수 있습니다.

```sh
xcode-select --install
```

## 소스에서 설치

[최신 GitHub 릴리스](https://github.com/nimdalkr/clamshell-toggle/releases/latest)에서 릴리스 태그를 확인하세요. GitHub 릴리스는 소스 코드 압축 파일을 제공합니다. 아래 명령은 `v1.0.1` 소스를 내려받아 현재 Mac에서 앱을 빌드합니다.

```sh
git clone --branch v1.0.1 --depth 1 https://github.com/nimdalkr/clamshell-toggle.git
cd clamshell-toggle
./scripts/build-install.sh
```

앱은 `~/Applications/Clamshell Toggle.app`에 설치되고 곧바로 실행됩니다. 첫 ON/OFF 때 macOS 관리자 인증 창이 한 번 나타납니다.

## 사용법

| 동작 | 결과 |
|---|---|
| 메뉴 막대 아이콘 왼쪽 클릭 | ON/OFF 전환 |
| 메뉴 막대 아이콘 오른쪽 클릭 | 상태 및 설정 메뉴 |
| 열린 노트북 아이콘 | 절전 방지 ON |
| 닫힌 노트북 아이콘 | 기본 절전 OFF |

앱을 처음 실행하면 로그인 자동 실행을 등록합니다. 오른쪽 클릭 메뉴에서 언제든 끌 수 있습니다.

## 권한과 보안

앱은 최초 인증 후 현재 사용자에게 아래 두 명령만 암호 없이 허용합니다.

```text
/usr/bin/pmset -b disablesleep 0
/usr/bin/pmset -b disablesleep 1
```

권한 파일은 `/private/etc/sudoers.d/clamshell-toggle-nimdal`입니다. 임시 파일은 예측 불가능한 이름과 `0600` 권한으로 만들고, `visudo` 검사를 통과한 경우에만 설치합니다. 다른 `pmset` 인자나 관리자 명령은 허용하지 않습니다.

macOS 15의 `pmset -g`는 이 값을 전원 프로필별 항목이 아닌 시스템 전역 `SleepDisabled`로 표시합니다. 앱은 이 값을 상태 표시와 적용 검증에 사용하며, OFF로 끄면 `SleepDisabled 0`을 확인합니다.

> [!CAUTION]
> ON 상태는 시스템 절전을 막아 배터리 소모와 발열을 늘릴 수 있습니다. 사용을 마치면 OFF로 복구하세요. MacBook 모델과 macOS 버전에 따라 배터리 클램쉘 동작이 다를 수 있습니다.

## 제거

```sh
./scripts/uninstall.sh
```

로그인 자동 실행과 제한 권한을 해제하고 앱을 Finder 휴지통으로 이동합니다. 앱 설정을 유지한 채 권한만 다시 설치하려면 오른쪽 클릭 메뉴의 `관리자 권한 다시 설정…`을 사용하세요.

## 개발

앱은 Objective-C와 AppKit으로 작성되며 Xcode 프로젝트 없이 빌드됩니다.

```sh
clang \
  -fobjc-arc \
  -fblocks \
  -Wall \
  -Wextra \
  -Werror \
  -framework Cocoa \
  Sources/main.m \
  -o /tmp/ClamshellToggle
```

## 기여

버그 제보와 개선 제안은 GitHub Issues로 남겨 주세요. 코드 변경은 작은 범위의 Pull Request와 재현·검증 방법을 함께 보내 주시면 좋습니다.

## 라이선스

[MIT](LICENSE)
