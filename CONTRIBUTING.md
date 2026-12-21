# Contributing

Bug reports and pull requests are welcome in Chinese or English. Start with a short description of expected and actual behavior, the app and macOS versions, and a minimal example using synthetic inputs.

1. Create a branch from `main`. Keep changes focused.
2. Run `python3 -I -B Tests/test_collector.py` and `swift test`.
3. For UI changes, check both the menu panel and the window using `./script/build_and_run.sh --verify`. Verify live, idle and disconnected states. Use generated data for any screenshots.
4. For packaging changes, run `./script/build_and_run.sh --package` on Apple silicon. Confirm the ZIP passes the signature, file and path checks.
5. Review staged files and the commit author email before pushing. See [GitHub email privacy](https://docs.github.com/en/account-and-profile/reference/email-addresses-reference). Never commit local settings, real usage records, private paths or signing material.

欢迎使用中文或英文提交问题和改进。请使用合成数据复现问题，提交前检查文件列表和 Git 邮箱。安全问题请查看 [SECURITY.md](SECURITY.md)。
