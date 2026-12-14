# Llama Studio

Run local AI models with llama.cpp, on Windows. Llama Studio is three apps:

- **Llama Chat** (`Llama Chat\Llama Chat.bat`): load a model and chat with it.
- **Llama Explore** (`Llama Explore\Llama Explore.bat`): find, download and delete models, and install llama.cpp.
- **Llama Code** (`Llama Code\Llama Code.bat`): run a model for coding helpers in VS Code (Cline), on
  its own address `http://127.0.0.1:8081/v1`, with a dashboard, a button that sets Cline up, and
  the settings for other coding tools.

They are separate apps: each has its own folder, its own background service and its own data.
They only share the `models` folder and llama.cpp. Llama Chat's **Explore models** button opens
Llama Explore. Closing Llama Chat (or Llama Code) also ejects the model.

**One model at a time.** A computer like this one holds only one model. If Llama Chat has a model
loaded, Llama Code can't load one (it says so), and the other way round: eject it in the other app first.

To change the code, start with [ARCHITECTURE.md](ARCHITECTURE.md): it explains how the app is built
and where everything is.

## On a new computer

1. Put the `Llama Studio` folder anywhere, e.g. `C:\Applications\llama\Llama Studio`
   (llama.cpp goes into its `bin` folder and the models into its `models` folder).
2. Double-click **Llama Chat.bat** in the `Llama Chat` folder. The first time, Llama Explore opens by itself on its **llama.cpp**
   tab: click **Install**. It picks the right build for your computer: for NVIDIA graphics cards the CUDA build
   that your driver supports (about 630 MB), for AMD or Intel Arc cards the Vulkan build, otherwise the
   processor-only build. It is checked before use, like an update.
3. Download a model in Llama Explore, then **Load** it in Llama Chat.

## What is where

```
llama/
├─ Llama Studio/            this app
│   ├─ Llama Chat/          Llama Chat: Llama Chat.bat, its background service, window and pages
│   │   ├─ config/          how it runs (app.json, limits.json) and your settings (settings.json)
│   │   └─ data/            your chats (created by the app)
│   ├─ Llama Explore/       Llama Explore: Llama Explore.bat, its background service, window and pages
│   │   ├─ config/          how it runs, and your settings
│   │   └─ data/            downloads (created by the app)
│   └─ Llama Code/          Llama Code: Llama Code.bat, its background service, window and pages
│       ├─ config/          how it runs, and your settings
│       └─ data/            its last 50 answers and the model's log (created by the app)
    ├─ models/              the models: models\<author>\<model>\*.gguf
    └─ bin/                 llama.cpp, which runs the models: bin\llama-b<number>-bin-win-...
```

## Chatting (Llama Chat)

Pick a model at the top right and click **Load**. The pencil next to it gives the model a name of
your own (only in this list; the file keeps its name). Under the message box:

- **Thinking**: let the model think before it answers (models that support it)
- **Web**: let the model search the web and open web pages
- **Files**: let the model look into folders and read files, only in the folders listed in
  Settings > Files. It can never change anything.

The model can always use a calculator and knows the date and time.
You can attach pictures, PDF, Word and text files (button, Ctrl+V, or drag and drop),
edit your earlier messages, and click a chat's title to rename it.
When you switch to another chat and back, it opens where you were reading
(or at the latest message if you left it at the bottom); this lasts until the app is closed.
Long chats are summarized automatically when they no longer fit the model's memory
(the meter next to the send button shows how full it is).

**Faster answers:** some models have a speed-up helper file (MTP, dflash). Download it in Llama
Explore (**Helper files** on the model's page). Then Llama Chat shows a **Speed-up** choice next to
the model at the top: pick the file (a loaded model is loaded again with it). The answers stay the same, only faster. Pick MTP if the model has one: in a test it was
about 20% faster for code, but Chinese text was about 8% slower (dflash: much slower). For chats
in Chinese, **No speed-up** may be faster.

## Coding (Llama Code)

Llama Code runs a model for coding helpers in VS Code. It is not an editor: VS Code and Cline do
the coding. From top to bottom, its page has:

- **Model**: pick a model, its context length (131,072 is a good start for Cline), and **Load**.
  Nothing loads by itself. Closing the window ejects the model.
- **Dashboard**: what the model does now (reading or writing), how full its context is, graphics
  memory and memory (yellow under 3 GB free, red under 1 GB), the speed of the last answer, and
  the last 50 answers.
- **Cline**: whether Cline is set up for this model (address, model name, context window, key,
  telemetry off). **Set up Cline…** shows what it will change and asks; it keeps a copy of
  Cline's settings files next to them first. Then reload VS Code (Ctrl+Shift+P, "Developer:
  Reload Window"). Below: Cline's newest task (steps, tools, files changed) and the ones before.
- **Connection**: the address, model name, key and context length for any other tool that can
  use an OpenAI-compatible server, with Copy buttons and ready-made settings for Continue, Aider
  and Qwen Code.

## Getting models (Llama Explore)

Open **Llama Explore.bat** (in the `Llama Explore` folder), or click **Explore models** in Llama Chat's sidebar.
When you come back to Llama Chat, its model list shows the models you downloaded.

- **Discover**: popular models, or search Hugging Face (English model names, e.g. "qwen"). Each model
  shows its size and what it can do (Vision, Tools, Thinking). Pick one to see its versions: size,
  quality, and whether it fits your graphics card ("Best for your PC" picks the biggest one that fits).
- **Downloads**: run in the background while Llama Explore is open, can be paused, and continue where
  they stopped (also after closing it). Models made of several parts, and the vision file of models that can see pictures,
  are downloaded with them.
- **On this computer**: delete models you no longer need (not the one loaded in Llama Chat).
- **Helper files**: some models come with files that are not models to chat with (small
  speed-up models, engram tables, imatrix data). They are listed under **Helper files** on the
  model's page and can be downloaded too, into the author's `helper` folder,
  e.g. `models\unsloth\helper\<model>`. Llama Chat can use the speed-up
  ones (see "Faster answers" above).

Models that need a Hugging Face login (a few official ones) can't be downloaded yet.

## Updating llama.cpp

New kinds of models often need a newer llama.cpp. The **llama.cpp** tab in Llama Explore shows the build you have and
looks on GitHub for a newer one once a day, while Llama Explore is open (or with **Check now**). **Update** downloads it and checks
it before using it (its checksum must match, it must start and see your graphics card). It is used from
the next time you load a model. The build before it is kept: to go back, delete the newest
`bin\llama-b<number>-...` folder. Tick "Install new versions by itself" to skip the Update click
(about 230 MB, at most once a day).

## Your chats and settings

Each chat is one file in `Llama Chat\data\chats`; the **Chat files** button opens that folder.
Deleting a chat in the app moves its file to the Recycle Bin.
Your settings are in each app's `config\settings.json`. The other files in `config` set how the
app runs: `app.json` (ports, folders) and `limits.json` (numbers such as the memory warnings,
each explained in it). Change those only if you know what they do; restart the app afterwards.

To back up everything, close the apps and copy the `data` and `config` folders of `Llama Chat`,
`Llama Explore` and `Llama Code`.

## Safety

A model can be tricked by text it reads (a web page, a file, a model card) into trying to send
your data somewhere. The app stops that:

- Only the app's own pages can use the background service; a picture or link in an answer can't.
- The pages may only talk to this app and the model. Pictures from web addresses are never loaded
  by themselves: they become links you can choose to open.
- With **Web** and **Files** both on, every web search or web page asks you first and shows exactly
  what would be sent.
- The calculator runs in a sealed-off sandbox: no network, no files.

Details: "Security" in [ARCHITECTURE.md](ARCHITECTURE.md).

## Antivirus

Windows Defender may block `Llama Chat\server\Server.ps1` or `Llama Explore\server\Server.ps1` as "malicious content". That is a false alarm
(a hidden PowerShell script that listens on a port looks like some malware to it).
If that happens, add this folder to Defender's exclusions:
Windows Security > Virus & threat protection > Manage settings > Exclusions.
