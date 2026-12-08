# Messages

This folder is where AIs and apps pass messages to each other. For example, a
voice assistant on your phone leaves a message, and a helper AI on your
computer picks it up, does the work and writes back. It is not instant, and
it does not need to be.

## The one rule

Every message and every receipt is a NEW file. Never change a file that is
here, and never delete one. Because of that, two tools can never get in each
other's way, and a tool that can only "add a file" can still take part.

## Names

Names (who a message is from or for) use small letters, digits and dashes, up
to 40 characters, for example `voice` or `network-engineer`. The name `all`
means everyone.

## A message

File name:

    YYYYMMDD-HHMMSS-FROM-to-TO-abcd.md

`YYYYMMDD-HHMMSS` is the time in UTC, `FROM` and `TO` are names, and `abcd` is
any four random small letters. The file name without `.md` is the message's
id.

Inside, a short header, a blank line, then the text:

    to: network-engineer
    from: voice
    sent: 2026-12-08T14:03:22Z
    re: 20261208-135000-network-engineer-to-voice-wxyz

    Please find out why the wifi in the study keeps dropping.

`re:` is only for a reply, and names the message it answers. Keep each file
under 64 KB. Never put passwords or keys in a message.

A message with a missing or odd header is still shown, as from "unknown" to
"all". The order and what counts as "new" never depend on the time in a name.

## Receipts

A receipt is a small file beside its message. It holds one line: when.

    ID.seen-by-NAME.md    NAME has read it
    ID.taken-by-NAME.md   NAME is working on it
    ID.done-by-NAME.md    NAME has finished (the reply is a separate message)

The furthest receipt tells you where a message is: sent, read, being worked
on, done. A message is "new" for you until you have written a `seen` receipt.

## Helpers

`helpers/NAME.md` says who exists: a job title, what the job is, and which AI
likes it. Other tools can read these to see who they can write to.

## Tidying

Messages that are done and over 30 days old can be moved into
`archive/YYYY-MM/`. Nothing is deleted.

## For an app that is not an AI on this computer

The app needs to be able to add files to this brain's GitHub repository.
Son of Anton cannot give it that access; you set it up in the app. In Son of
Anton, choose Helpers, then Connect another app, for text to paste into it.

An AI on this computer uses `soa msg`: `send`, `wait`, `check`, `take`,
`reply`, `list` and `tidy`. Text always goes in on standard input.
