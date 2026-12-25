# jira-to-na

Setting it up is in [Import from Jira](../docs/jira.md).

- It reads Jira through Atlassian's [acli](https://developer.atlassian.com/cloud/acli/), so no token is kept here. `acli: '/path/to/acli'` in the settings says where it is, if it isn't found by itself.
- `--config <file>` uses other settings than `~/.config/jira-to-na/config.json5`.
- The `@jira(status)` tag marks what the import looks after. Other items are never changed, nor is anything in Archive.
- `statusTags` are added and removed only when the status in Jira changes, so tags you change yourself stay that way.
- If Jira can't be read, nothing is written.
- `doing` entries aren't finished along with an item; the output says so when one may be running.

## The settings file

`config.json5` is [JSON5](https://json5.org): JSON that also allows `//` comments, names without quotes, text in single quotes, and a comma after the last item. Single quotes help because Jira searches often contain double quotes, such as `status = "In Review"`, which ordinary JSON would need a backslash for.

Ordinary JSON works too, but the file still has to be called `config.json5`, unless you use `--config`. A setting it doesn't know is an error, so a misspelled name doesn't go unnoticed.

## Running it on a schedule

Save this as `~/Library/LaunchAgents/local.jira-to-na.plist`, with your own paths, to run it every hour:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.jira-to-na</string>
<key>ProgramArguments</key><array><string>/Users/you/na-viewer/dist/jira-to-na</string></array>
<key>StartInterval</key><integer>3600</integer>
<key>StandardOutPath</key><string>/Users/you/Library/Logs/jira-to-na.log</string>
<key>StandardErrorPath</key><string>/Users/you/Library/Logs/jira-to-na.log</string>
</dict></plist>
```

Then load it:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.jira-to-na.plist
```
