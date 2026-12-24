# Contributing

Start with [native development](docs/development.md). Keep related changes together and use Conventional Commits. Include Chinese and English UI text, permission requirements and the official API reference for new operations.

Use synthetic accounts for tests. Never modify an existing production resource to validate a change. Explicitly authorized write tests must create a unique test-refactor- resource, verify the returned ID and name before each change, and confirm cleanup.

Run the narrowest relevant checks and describe their results. Redact screenshots and logs. Keep local configuration and private notes out of Git.
