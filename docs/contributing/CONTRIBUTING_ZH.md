# Contribution Guide

Thank you for considering contributing to BeeCount! 🎉

This guide will help you understand how to participate in project development, report issues, submit code, and more. We welcome all forms of contributions, whether it's code, documentation, translations, or suggestions.

## 📋 Table of Contents

- [Code of Conduct](#code-of-conduct)
- [How Can I Contribute?](#how-can-i-contribute)
- [Reporting Bugs](#reporting-bugs)
- [Proposing New Features](#proposing-new-features)
- [Code Contribution Workflow](#code-contribution-workflow)
- [Development Environment Setup](#development-environment-setup)
- [Code Standards](#code-standards)
- [Commit Message Standards](#commit-message-standards)
- [Pull Request Workflow](#pull-request-workflow)
- [Translation Contributions](#translation-contributions)
- [Documentation Contributions](#documentation-contributions)
- [Questions and Discussions](#questions-and-discussions)

## Code of Conduct

### Our Pledge

In the interest of fostering an open and welcoming environment, we as contributors and maintainers pledge to make participation in our project and our community a harassment-free experience for everyone, regardless of age, body size, disability, ethnicity, sex characteristics, gender identity and expression, level of experience, education, socio-economic status, nationality, personal appearance, race, religion, or sexual orientation and identity.

### Our Standards

Examples of behavior that contributes to creating a positive environment include:

- Using welcoming and inclusive language
- Respecting differing viewpoints and experiences
- Gracefully accepting constructive criticism
- Focusing on what is best for the community
- Showing empathy towards other community members

### Enforcement

Instances of unacceptable behavior may be reported by contacting the project team at sunxiaoyes@outlook.com. All complaints will be reviewed and investigated and will result in a response that is deemed necessary and appropriate.

## How Can I Contribute?

### 🐛 Reporting Bugs

Found an issue? Please let us know via [GitHub Issues](https://github.com/TNT-Likely/BeeCount/issues).

### 💡 Proposing New Features

Have a great idea? We'd love to hear it! Please first check [Issues](https://github.com/TNT-Likely/BeeCount/issues) and [Discussions](https://github.com/TNT-Likely/BeeCount/discussions) to see if someone else has already proposed it.

### 💻 Contributing Code

- Fixing bugs
- Implementing new features
- Optimizing performance
- Refactoring code

### 📝 Improving Documentation

- Improving the README
- Adding usage tutorials
- Adding code comments
- Writing Wiki pages

### 🌍 Contributing Translations

Help us translate the application into more languages so that more people can use it.

### 🎨 Design Contributions

- UI/UX improvement suggestions
- Icon design
- Screenshots and promotional materials

#### 🐝 Logo Community Co-Creation

BeeCount 4.0 is officially live, and we are inviting the community to help re-design the product logo together.

- [View Logo Design Requirements, Delivery Specifications, and Licensing Instructions](https://github.com/TNT-Likely/BeeCount/blob/main/docs/branding/LOGO_DESIGN_CHALLENGE.md)
- [Go to Logo Co-Creation Activity Submission / Discussion](https://github.com/TNT-Likely/BeeCount/issues/608)
- [View Figma Design Source File](https://www.figma.com/design/s7bi4zexefEZkHf6TlHiWX/BeeCount)
- [Browse BeeCount-Design Resource Repository](https://github.com/TNT-Likely/BeeCount-Design)

Contributors retain copyright to their work; before selected works are officially used in the product, licensing and attribution methods will be confirmed in writing with the designer.

## Reporting Bugs

### Pre-submission Checklist

Before submitting a bug report, please:

1. Check the [FAQ](https://github.com/TNT-Likely/BeeCount/wiki/常见问题-FAQ) to see if the issue already has a solution
2. Search [Existing Issues](https://github.com/TNT-Likely/BeeCount/issues) to confirm the issue hasn't been reported
3. Ensure you are using the latest version

### How to Report

Please include the following information when creating an issue:

**Bug Description**
- Describe the bug concisely and clearly
- What was the expected behavior
- What actually happened

**Steps to Reproduce**
1. Open the app
2. Tap '...'
3. Enter '...'
4. See error

**Environment Information**
- Operating System: [e.g., Android 13, iOS 16.5]
- Device Model: [e.g., Pixel 7, iPhone 14]
- App Version: [e.g., v0.1.5]
- Cloud Service Configuration: [Supabase / WebDAV / Local Mode]

**Screenshots or Logs**
If possible, please provide screenshots or error logs.

**Example Issue**

```markdown
**Bug Description**
When adding a transaction, if the amount exceeds 6 digits, the save button is unresponsive.

**Steps to Reproduce**
1. Open the app, tap "+" to add a transaction
2. Select any category
3. Enter amount 1000000
4. Tap the save button
5. No reaction, transaction not saved

**Expected Behavior**
Should be able to save large transactions, or show an amount limit prompt.

**Environment Information**
- Operating System: Android 13
- Device: Xiaomi 13
- App Version: v0.1.5
- Cloud Service: Local mode

**Screenshots**
[Attach screenshot]
```

## Proposing New Features

We welcome new feature suggestions! Before submitting:

1. Check the "Ideas" category in [Discussions](https://github.com/TNT-Likely/BeeCount/discussions)
2. Confirm the feature aligns with project goals (privacy-first, open-source, self-hosted)
3. Consider the practicality and universality of the feature

### Feature Suggestion Template

```markdown
**Feature Description**
Briefly describe the feature you would like to add.

**Use Case**
Describe what problem this feature solves and under what circumstances it is used.

**Suggested Implementation** (Optional)
If you have technical suggestions, please explain in detail.

**Alternatives** (Optional)
Have you considered other solutions?

**Additional Information**
Other relevant information, reference links, or screenshots.
```

## Code Contribution Workflow

### 1. Fork the Repository

Click the "Fork" button in the upper right corner of the GitHub page to fork the repository to your account.

### 2. Clone Locally

```bash
git clone https://github.com/YourUsername/BeeCount.git
cd BeeCount
```

### 3. Add Upstream Repository

```bash
git remote add upstream https://github.com/TNT-Likely/BeeCount.git
```

### 4. Create Feature Branch

```bash
git checkout -b feature/your-feature-name
# Or
git checkout -b fix/your-bug-fix
```

Branch naming conventions:
- `feature/feature-name` - New feature
- `fix/issue-description` - Bug fix
- `refactor/module-name` - Refactoring
- `docs/doc-name` - Documentation update

### 5. Develop and Test

- Follow [Code Standards](#code-standards)
- Write necessary comments
- Test your changes

### 6. Commit Changes

```bash
git add .
git commit -m "feat: add a feature"
```

Follow [Commit Message Standards](#commit-message-standards).

### 7. Sync Upstream Changes

```bash
git fetch upstream
git rebase upstream/main
```

### 8. Push to Your Fork

```bash
git push origin feature/your-feature-name
```

### 9. Create Pull Request

1. Visit your Fork repository page
2. Click "Compare & pull request"
3. Fill out the PR description (see [below](#pull-request-workflow))
4. Submit the PR

## Development Environment Setup

### System Requirements

- **Flutter SDK**: 3.27.0 or higher
- **Dart SDK**: 3.6.0 or higher
- **IDE**: VS Code or Android Studio (Flutter extension recommended)
- **Operating System**: macOS, Linux, or Windows

### Installation Steps

1. **Install Flutter**

Visit the [Flutter Website](https://flutter.dev/docs/get-started/install) and follow the instructions to install.

Verify installation:
```bash
flutter doctor
```

2. **Clone Project**

```bash
git clone https://github.com/TNT-Likely/BeeCount.git
cd BeeCount
```

3. **Install Dependencies**

```bash
flutter pub get
```

4. **Run Code Generation**

```bash
dart run build_runner build --delete-conflicting-outputs
```

5. **Run Application**

```bash
# Android
flutter run --flavor dev -d android

# iOS
flutter run -d ios
```

**Note**: Cloud service configuration is completed via in-app UI (Profile → Cloud Services), no configuration files needed.

### Project Structure

```
lib/
├── data/              # Data layer
│   ├── db.dart       # Database definition
│   ├── models/       # Data models
│   └── repository.dart # Data repository
├── pages/            # UI pages
│   ├── home/         # Home page
│   ├── charts/       # Charts page
│   ├── ledgers/      # Ledgers page
│   └── mine/         # Profile
├── widgets/          # Common components
│   ├── ui/           # UI base components
│   └── biz/          # Business components
├── cloud/            # Cloud services
│   ├── supabase_auth.dart
│   └── supabase_sync.dart
├── l10n/             # Internationalization resources
├── providers.dart    # Riverpod state management
├── styles/           # Theme styles
└── utils/            # Utility functions
```

### Common Commands

```bash
# Run tests
flutter test

# Code formatting
dart format .

# Static analysis
flutter analyze

# Build APK
flutter build apk --flavor prod --release

# Regenerate code
dart run build_runner build --delete-conflicting-outputs

# Watch for file changes and auto-generate
dart run build_runner watch
```

## Code Standards

### Desktop Widgets

Before adding or modifying iOS/Android desktop widgets, please follow the [Desktop Widget Development Guide](HOME_WIDGETS_ZH.md). This includes off-screen rendering constraints, dual-platform preview resources, automated tests, and simulator acceptance checklists.

### Dart Code Style

Follow the [Effective Dart](https://dart.dev/guides/language/effective-dart) guidelines:

1. **Naming Conventions**
   - Class names: `PascalCase`
   - Functions/variables: `camelCase`
   - Constants: `lowerCamelCase` (Dart convention)
   - Private members: Start with `_`

2. **Formatting**
   - Use `dart format` for automatic formatting
   - Line length limit 80 characters
   - Use 2-space indentation

3. **Comments**
   - Public APIs use `///` documentation comments
   - Inline comments for complex logic
   - Avoid meaningless comments

```dart
/// Calculates total income and expenses for the specified month
///
/// [ledgerId] Ledger ID
/// [year] Year
/// [month] Month (1-12)
/// Returns a Map containing income and expenses
Future<Map<String, double>> calculateMonthlyTotal(
  int ledgerId,
  int year,
  int month,
) async {
  // Implementation...
}
```

4. **Null Safety**
   - Fully utilize Dart's null safety features
   - Avoid using `!` forced unwrapping; use `?.` and `??`
   - Function parameters use `required` or provide default values

### Flutter Component Standards

1. **Widget Structure**
   - Prefer `const` constructors
   - Break large widgets into smaller components
   - Use `build` method to return a single widget

2. **State Management**
   - Use Riverpod for state management
   - Provider names end with `Provider`
   - Avoid directly operating on the database inside widgets

```dart
final ledgersProvider = FutureProvider<List<Ledger>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  return repo.getAllLedgers();
});
```

3. **Performance Optimization**
   - Use `const` widgets
   - Avoid creating new objects inside the `build` method
   - Use `ListView.builder` appropriately

### Database Standards

1. **Drift Table Definition**
   - Table names use plural forms (`Transactions`, `Categories`)
   - Field names use camelCase
   - Add necessary indexes

```dart
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get ledgerId => integer().references(Ledgers, #id)();
  TextColumn get description => text().nullable()();
  RealColumn get amount => real()();
  DateTimeColumn get date => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
```

2. **Query Optimization**
   - Use indexes to accelerate queries
   - Avoid N+1 queries
   - Use stream queries to respond to data changes

## Commit Message Standards

We use [Conventional Commits](https://www.conventionalcommits.org/) specification compatible with [commitlint](https://commitlint.js.org/).

### Format

```
<type>(<scope>): <short description>

[optional detailed description]

[optional footer]
```

### Types

- `feat`: New feature
- `fix`: Bug fix
- `refactor`: Code refactoring (no functional changes)
- `style`: Code style adjustments (no functional impact)
- `perf`: Performance optimization
- `test`: Adding or modifying tests
- `docs`: Documentation updates
- `chore`: Build process or auxiliary tool changes
- `ci`: CI/CD configuration changes
- `revert`: Revert previous commits

### Scope

The scope indicates the module affected by the change; can be omitted if no clear module. Common scopes include:

- `ai`, `cloud`, `sync`, `data`, `ui`, `i18n`
- `docs`, `ci`, `deps`, `release`, `repo`

### Examples

```bash
# New feature
git commit -m "feat(budget): add budget feature"

# Bug fix
git commit -m "fix(sync): fix data loss issue during cloud sync"

# With detailed description
git commit -m "refactor(data): refactor database query logic

- Optimize index usage
- Reduce redundant queries
- Improve query performance by approx. 30%"

# Documentation update
git commit -m "docs(cloud): update Supabase configuration documentation"

# Performance optimization
git commit -m "perf(home): optimize home list rendering performance"
```

### Notes

- Keep short descriptions under 50 characters
- Use imperative mood ("add" rather than "added")
- Detailed descriptions should explain "why" rather than "what"
- Title format `type(scope): subject`; use `type: subject` when no suitable scope exists
- Do not end the subject with periods, exclamation marks, etc.

## Pull Request Workflow

### PR Title

Must be compatible with commitlint and follow the same full format as commit messages; Squash merge uses this title as the merge commit title. For example:
- `feat(currency): add multi-currency support`
- `fix(sync): fix WebDAV sync failure`

Do not use titles lacking a type such as `update code`, `fix issue`, `AI assistant experience upgrade`.

### PR Description Template

```markdown
## Change Type
- [ ] New Feature
- [ ] Bug Fix
- [ ] Documentation Update
- [ ] Code Refactoring
- [ ] Performance Optimization
- [ ] Other

## Change Description
Briefly describe what this PR does.

## Related Issue
Closes #123

## Testing Status
- [ ] Tested on Android
- [ ] Tested on iOS
- [ ] Unit tests added
- [ ] Integration tests added

## Screenshots (if applicable)
[Attach screenshot or GIF]

## Checklist
- [ ] Code follows project standards
- [ ] Ran `dart format` to format code
- [ ] Ran `flutter analyze` with no warnings
- [ ] Updated related documentation
- [ ] Commit message complies with standards
```

### Review Process

1. **Automated Checks**
   - CI/CD build passes
   - Code format check passes
   - Static analysis has no errors

2. **Code Review**
   - Maintainers will review your code
   - May request modifications
   - Please reply to comments promptly

3. **Merging**
   - Merged after review approval
   - Your contribution will appear in the next release

### PR Best Practices

- **Keep PRs small and focused**: One PR does one thing
- **Keep up to date**: Stay in sync with the main branch
- **Respond to comments**: Actively reply to review feedback
- **Improve testing**: Ensure new features have sufficient test coverage
- **Update documentation**: Functional changes must be accompanied by documentation updates

## Translation Contributions

BeeCount officially maintains 3 languages (Simplified Chinese, Traditional Chinese, English) and accepts community-contributed translations for other languages. Contributions of new languages or improvements to existing translations are welcome.

### Currently Supported Languages

**Officially Maintained:**

- Simplified Chinese (zh)
- Traditional Chinese (zh_Hant)
- English (en)

**Community Contributions:**

- 한국어 / Korean (ko)
- Русский / Russian (ru)

Korean and Russian translations are updated by the community as needed. Missing copy will fall back to English. PRs to add or improve translations are welcome.

### Adding a New Language

1. **Create Translation File**

Create a new `.arb` file under the `lib/l10n/` directory:

```
lib/l10n/app_<language_code>.arb
```

For example, adding Italian:
```
lib/l10n/app_it.arb
```

2. **Copy Template**

Copy the content of `app_en.arb` and translate all strings:

```json
{
  "appName": "BeeCount",
  "home": "Casa",
  "charts": "Grafici",
  "ledgers": "Conti",
  "mine": "Mio",
  ...
}
```

3. **Test Translation**

```bash
flutter pub get
flutter run
```

Switch to the new language in the app settings to verify translation effects.

4. **Submit PR**

```bash
git add lib/l10n/app_it.arb
git commit -m "feat: add Italian translation"
git push origin feature/add-italian-translation
```

### Improving Existing Translations

If you find translation errors or areas for improvement:

1. Edit the corresponding `.arb` file
2. Submit a PR explaining the reason for the changes

## Documentation Contributions

### Document Types

1. **README**: Project introduction and quick start
2. **Wiki**: Detailed usage tutorials
3. **Code Comments**: API documentation
4. **Contribution Guide**: This document

### Documentation Standards

1. **Language**
   - README provides bilingual versions
   - Wiki primarily uses Chinese
   - Code comments use Chinese

2. **Formatting**
   - Use Markdown format
   - Follow [Markdown Style Guide](https://google.github.io/styleguide/docguide/style.html)
   - Add table of contents and section links

3. **Content**
   - Clear and concise
   - Provide example code
   - Add screenshot instructions
   - Keep updated

### Updating Documentation

Found a documentation issue or need additions?

1. Fork the repository
2. Edit the documentation file
3. Submit a PR

Example:
```bash
git checkout -b docs/improve-supabase-guide
# Edit documentation
git commit -m "docs: improve Supabase configuration instructions"
git push origin docs/improve-supabase-guide
```

## Questions and Discussions

### When to Use Issues

- Report bugs
- Propose feature requests
- Ask specific technical questions

### When to Use Discussions

### Community Communication

- [GitHub Discussions](https://github.com/TNT-Likely/BeeCount/discussions) - Project discussions
- [V2EX Post](https://www.v2ex.com/t/1168480) - Chinese Community
- Email: sunxiaoyes@outlook.com - Direct contact

## Recognizing Contributors

All contributors are recorded in the project's contributors list. Major contributions receive special thanks in Release Notes.

## License and Contributor License Terms

This project uses a dual-licensing model ("Free for personal use, paid for commercial use", see [LICENSE](../../LICENSE)). By submitting contributions (code/translations/documentation, etc.), you agree to the contributor license terms in root [CONTRIBUTING.md](../../CONTRIBUTING.md#贡献者许可条款contributor-license-terms): your contributions are licensed under the repository LICENSE, while granting project maintainers re-licensing rights including commercial licenses; you retain copyright to your contributions.

---

Thank you again for your contributions! 🙏

If you have any questions, feel free to contact us via [Issues](https://github.com/TNT-Likely/BeeCount/issues) or [Discussions](https://github.com/TNT-Likely/BeeCount/discussions).
