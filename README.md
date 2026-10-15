# TEAMZZAZAN iOS build

This package contains one Swift source file, an XcodeGen project specification, and a GitHub Actions workflow.

1. Put all files, including `.github/workflows/ios-build.yml`, at the root of your GitHub repository.
2. Open **Actions → iOS build → Run workflow**. A push changing these files also triggers a build.
3. Check the build result. Download `TEAMZZAZAN-iOS-Simulator` from a successful run. If it fails, download `TEAMZZAZAN-iOS-Build-Log`.

The artifact is an **unsigned iOS Simulator app** for build verification. It is not an installable iPhone IPA. An installable IPA requires Apple signing credentials, provisioning, and a separate signed archive workflow. No secret keys are contained in this project.

The current Swift source is a functional port in progress. GitHub build success validates compilation, not Android visual or feature parity. In particular, background push notifications and Android APK update behavior have not been ported.
