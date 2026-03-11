---
name: rcc-release
description: Build and deploy RemoteCC from dev branch to production. Merges dev→main, builds release binary, deploys to ~/.remotecc/bin/ and secondary machines, restarts dcserver. Use when development is complete and ready to release.
---

RemoteCC 트렁크 기반 릴리즈 스킬.

## Pre-checks

1. 현재 브랜치가 `dev`인지 확인 (`git branch --show-current`)
2. 커밋되지 않은 변경사항이 있으면 커밋 먼저 요청
3. `cargo check` 로 컴파일 오류 없는지 확인

## Release Flow

1. **main으로 머지**
   ```bash
   cd ~/remotecc
   git checkout main
   git merge dev --no-ff -m "release: v<VERSION>"
   ```

2. **버전 범프** (필요한 경우)
   - `Cargo.toml` line 3의 version 수정
   - 커밋: `chore: bump version to v<VERSION>`

3. **릴리스 빌드 + 로컬 배포**
   ```bash
   cd ~/remotecc
   python3 build.py --macos
   ```
   > 빌드 완료 시 `~/.remotecc/bin/remotecc`에 자동 배포 + codesign 처리됨

4. **원격 머신 배포** (멀티 머신 환경인 경우)
   ```bash
   scp -P 22 dist/remotecc-macos-aarch64 <user>@<remote-ip>:~/.remotecc/bin/remotecc
   ssh <user>@<remote-ip> "chmod +x ~/.remotecc/bin/remotecc && codesign --force --sign - ~/.remotecc/bin/remotecc"
   ```
   > `<user>`와 `<remote-ip>`는 환경에 맞게 설정. Tailscale IP 등 사용.

6. **dcserver 재시작**
   ```bash
   ~/.remotecc/bin/remotecc --restart-dcserver
   ```

7. **태그**
   ```bash
   git tag v<VERSION>
   git push origin main --tags
   ```

8. **dev 브랜치를 main 위로 리베이스**
   ```bash
   git checkout dev
   git rebase main
   ```

## Post-release

- dcserver tmux 세션 확인: `tmux ls`
- Discord 채널에서 응답 테스트
- 보고: 배포된 버전, 바이너리 크기, 변경 요약

## Safety

- dcserver 재시작 시 Claude 작업 세션(remoteCC-*)은 건드리지 않음
- 고아 세션은 새 dcserver 기동 시 자동 정리됨
- 원격 머신 SSH: `<user>@<remote-ip>`
