# 연희선 철도 (iOS)

Android 앱 `연희선 철도` (`kr.co.fusionland`, v2.2.31)를 iOS(iOS 17.0+) 네이티브 SwiftUI + Go WireGuard 앱으로 이식한 프로젝트입니다.

## 주요 기능
- **레트로 5덕 / 25덕 테마 & 픽셀 아트 철도 주행 씬**: 37개 역 수집, 날씨/해상교/고산 전망, 5덕 자격시험(퀴즈 50문제), 오마케 역 다시 보기, 최대 64량 자율 편성, 14종 앱 아이콘 변경 지원
- **WireGuard VPN (Feather 사이드로드 호환)**: 별도의 NetworkExtension(`.appex`) 권한 없이도 개인/배포 인증서로 깔끔하게 설치되도록 `wireguard-go` (`tun/netstack`) + 로컬 HTTP CONNECT 프록시 + `WKWebsiteDataStore.proxyConfigurations`로 앱 내 웹뷰 트래픽을 암호화 터널링
- **위치 & 기기 정보 테스트 웹뷰**: 모의 좌표(5m 흔들림 옵션) / 실제 GPS 위치, Android/iPhone/직접 입력 User-Agent, `navigator.userAgentData` Client Hints, PWA 독립 실행 모드, 출발 전 ipify/좌표/기기 검증(`verify.html`) 및 내장 테스트(`test.html`)
- **암호화 백업(`.yhr`) 호환**: Android 버전과 동일한 PBKDF2-HMAC-SHA256 + AES-256-GCM 포맷으로 백업 및 복원 지원

## IPA 다운로드 및 설치 (Feather)
1. GitHub **Releases** 또는 **Actions → Build iOS IPA → Artifacts**에서 `YeonhuiRail-iOS.ipa`를 다운로드합니다.
2. Feather에서 보유 중인 인증서(`.p12` + `.mobileprovision`)로 서명 후 설치합니다.
