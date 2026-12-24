# Llama Studio

Run local AI models with llama.cpp, on Linux. Llama Studio is three apps:

- **Llama Chat**: load a model and chat with it.
- **Llama Explore**: find, download and delete models, and install llama.cpp.
- **Llama Code**: run a model for coding agents (OpenCode, for example), on its own address
  `http://127.0.0.1:8081/v1`, with a dashboard and the settings for coding tools.

They are separate apps: each has its own folder, its own background service and its own data.
They only share the `models` folder and llama.cpp. Llama Chat's **Explore models** button opens
Llama Explore. Closing Llama Chat (or Llama Code) also ejects the model.

**One model at a time.** A computer like this one holds only one model. If Llama Chat has a model
loaded, Llama Code can't load one (it says so), and the other way round: eject it in the other app
first. The same goes for a llama-server you started by hand: the apps never stop it for you.

To change the code, start with [ARCHITECTURE.md](ARCHITECTURE.md): it explains how the app is built
and where everything is. The Windows version is on the branch `main`.

## Starting the apps

Put the apps into the desktop's menu once, then start them like any other program:

```
python3 tools/make_shortcut.py
```

For icons on the desktop, add `--desktop`.

Or start one directly: `"Llama Chat/start.sh"` (the same file is in each app's folder).

## On a new computer

1. Llama Studio uses what comes with Linux Mint and Ubuntu desktops. If it says that something is
   missing: `sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-webkit2-4.1 curl`
2. Put the `llama-studio` folder anywhere. Start **Llama Chat**. The first time, Llama Explore
   opens by itself: go to its **llama.cpp** tab and click **Install**. It picks the right build for
   your computer: for NVIDIA graphics cards the CUDA build that your driver supports, for AMD or
   Intel Arc cards the Vulkan build, otherwise the processor-only build. It is checked before use.
3. Download a model in Llama Explore, then load it in Llama Chat.

**Models or llama.cpp you have already** can be linked instead of moved or downloaded again:

```
ln -s ~/my-models models
mkdir -p bin
ln -s ~/my-llama.cpp bin/llama-b13517-bin-ubuntu-cuda-13.5-x64
```

The name in `bin` must have the build number and the kind of the build, as in the second example.
Deleting a model in Llama Explore deletes the real file, also behind a link.

## What is where

```
llama-studio/
├─ Llama Chat/          start.sh, its background service, window and pages
│   ├─ config/          how it runs (app.json, limits.json) and your settings (settings.json)
│   ├─ Projects/        one folder for each project
│   └─ data/            your chats (created by the app)
├─ Llama Explore/       the same; its data folder has the downloads
├─ Llama Code/          the same; its data folder has the last 50 answers and the model's log
├─ models/              the models: models/<author>/<model>/*.gguf
└─ bin/                 llama.cpp, which runs the models: bin/llama-b<number>-bin-ubuntu-...
```

## Chatting (Llama Chat)

Everything you need is in the message box:

- **The model**: click its name for the list. Click a model to load it; **Eject** takes the loaded
  one out of memory. The pencil gives a model a name of your own (only in this list; the file keeps
  its name). **Load** loads the one that is shown.
- **+**: add pictures, PDF, Word and text files (also with Ctrl+V, or drag and drop).
- **Web** (the globe): let the model search the web and open web pages.
- **Thinking** (the light bulb): let the model think before it answers (models that support it).
- **The ring** shows how full the model's memory is. Long chats are summarized automatically when
  they no longer fit; click the ring to do it now.

The button at the top left (or Ctrl+B) folds the chat list away and back.
The model can always use a calculator and knows the date and time. You can edit your earlier
messages, and click a chat's title to rename it. When you switch to another chat and back, it opens
where you were reading (or at the latest message if you left it at the bottom); this lasts until
the app is closed.

**Projects** (on the left, the **+** next to it makes one): a project is a folder of files that its
chats share. In a project chat the model can read the project's files, and files you add to a
message are also saved there. It can never change anything, and never reads other folders.

**Faster answers:** some models have a speed-up helper file (MTP, dflash). Download it in Llama
Explore (**Helper files** on the model's page). Then the model list in Llama Chat shows a
**Speed-up** choice. The answers stay the same, only faster. Pick MTP if the model has one: in a
test it was about 20% faster for code, but Chinese text was about 8% slower (dflash: much slower).
For chats in Chinese, **No speed-up** may be faster.

## Coding (Llama Code)

Llama Code runs a model for coding agents. It is not an editor: an agent such as OpenCode does the
coding and uses the model at `http://127.0.0.1:8081/v1`. From top to bottom, its page has:

- **Model**: pick a model, its context length (131,072 is a good start for coding agents), and **Load**.
  Nothing loads by itself. Closing the window ejects the model.
- **Dashboard**: what the model does now (reading or writing), the conversation size (how big
  the last request was), graphics memory and memory (yellow under 3 GB free, red under 1 GB),
  the speed of the last answer, and the last 50 answers.
- **Connection**: the address, model name, key and context length for any tool that can
  use an OpenAI-compatible server, with Copy buttons and ready-made settings for Continue, Aider
  and Qwen Code.

A coding agent can run commands and change files. Give it a place where it can do no harm:
[docs/agent-sandbox.md](docs/agent-sandbox.md) shows how that was done on Windows.

## Getting models (Llama Explore)

Open **Llama Explore**, or click **Explore models** in Llama Chat's sidebar. When you come back to
Llama Chat, its model list shows the models you downloaded.

- **Discover**: popular models, or search Hugging Face (English model names, e.g. "qwen"). Each model
  shows its size and what it can do (Vision, Tools, Thinking). Pick one to see its versions: size,
  quality, and whether it fits your graphics card ("Best for your PC" picks the biggest one that fits).
- **Downloads**: run in the background while Llama Explore is open, can be paused, and continue where
  they stopped (also after closing it). Models made of several parts, and the vision file of models
  that can see pictures, are downloaded with them.
- **On this computer**: delete models you no longer need (not the one that is loaded).
- **Helper files**: some models come with files that are not models to chat with (small
  speed-up models, n-gram tables, imatrix data). They are listed under **Helper files** on the
  model's page and can be downloaded too, into the author's `helper` folder,
  e.g. `models/unsloth/helper/<model>`. Some models (Qwen4) need their n-gram table to run: Llama
  Chat and Llama Code find it there by themselves.

Models that need a Hugging Face login (a few official ones) can't be downloaded yet.

## Updating llama.cpp

New kinds of models often need a newer llama.cpp. The **llama.cpp** tab in Llama Explore shows the
build you have and looks on GitHub for a newer one once a day, while Llama Explore is open (or with
**Check now**). **Update** downloads it and checks it before using it (its checksum must match, it
must start and see your graphics card). It is used from the next time you load a model. The build
before it is kept: to go back, delete the newest `bin/llama-b<number>-...` folder. Tick "Install new
versions by itself" to skip the Update click (at most once a day).

## Your chats and settings

Each chat is one file in `Llama Chat/data/chats`; the **Chat files** button opens that folder.
Deleting a chat in the app moves its file to the trash.
Your settings are in each app's `config/settings.json`. The other files in `config` set how the
app runs: `app.json` (ports, folders) and `limits.json` (numbers such as the memory warnings,
each explained in it). Change those only if you know what they do; restart the app afterwards.

To back up everything, close the apps and copy the `data` and `config` folders of the three apps,
and `Llama Chat/Projects`.

## Safety

A model can be tricked by text it reads (a web page, a file, a model card) into trying to send
your data somewhere. The app stops that:

- Only the app's own pages can use the background service; a picture or link in an answer can't.
- The pages may only talk to this app and the model. Pictures from web addresses are never loaded
  by themselves: they become links you can choose to open.
- In a project chat with **Web** on, every web search or web page asks you first and shows exactly
  what would be sent.
- The calculator runs in a sealed-off sandbox: no network, no files.

Details: "Security" in [ARCHITECTURE.md](ARCHITECTURE.md).

## License

MIT (see `LICENSE`). The libraries in the `vendor/` folders keep their own licenses:
see `THIRD-PARTY-NOTICES.md`.
