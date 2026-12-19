# =====================================================================
#  Projects in Llama Chat's real window: "+" makes a project and starts a chat
#  in it, shown under the project as a tree; a file added to a message is
#  attached and saved in the project folder; the model's file tools read it;
#  web tools ask first in a project chat; "New chat" outside a project; the
#  "Move to a project" window; folding a project; "View all"; deleting.
#
#  Run:  python3 "Llama Chat/tests/projects_page_test.py"
# =====================================================================

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish, wait_until   # noqa: E402

NAME = 'Biology'
STATE = "const { state } = await import('./js/state.js');"

# The tool names the model gets for the chat on screen, and whether web_search asks first
READ_TOOLS = f"""{STATE} const {{ availableTools }} = await import('./js/tools/registry.js');
const tools = availableTools(state.currentChat);
const web = tools.find((tool) => tool.definition.name === 'web_search');
return tools.map((tool) => tool.definition.name).join(',') + '|asks=' + String(web.run).includes('askPermission');"""

# The project's group on the left: "<chats shown>|<notes>", or "missing"
READ_GROUP = """const group = document.querySelector('#projectList .project-group');
if (!group) return 'missing';
const notes = [...group.querySelectorAll('.project-note')].map((note) => note.textContent).join(',');
return group.querySelectorAll('.project-chats .chat-item').length + '|' + notes;"""

READ_CHAT_PROJECT = f"{STATE} return state.currentChat.project || '(none)';"

DROP_FILE = """const files = new DataTransfer();
files.items.add(new File(['Photosynthesis turns light into sugar.'], 'biology notes.txt', { type: 'text/plain' }));
document.dispatchEvent(new DragEvent('drop', { dataTransfer: files, bubbles: true })); return 1;"""


def test_making(window, projects):
    print('--- Making a project')
    window.prompt_answer = NAME
    window.click('#newProjectButton')
    check('the project is on the left with its new chat under it',
          wait_until_group(window, '1|'), window.run(READ_GROUP))
    check('its folder is made', (projects / NAME).is_dir())
    check('the chat on screen is in the project', window.run(READ_CHAT_PROJECT) == NAME)
    tools = window.run(READ_TOOLS)
    check('the model gets the file tools', 'list_folder,read_file' in tools, tools)
    check('web tools ask first', tools.endswith('asks=true'), tools)


def wait_until_group(window, expected):
    return wait_until(lambda: window.run(READ_GROUP) == expected, seconds=10)


def test_adding_file(window, projects):
    print('--- Adding a file to a message')
    window.run(DROP_FILE)
    saved = projects / NAME / 'biology notes.txt'
    check('the file is saved in the project folder', wait_until(lambda: window.pause(0.1) or saved.is_file()))
    attached = window.wait_for(f"{STATE} return state.pendingFiles.map((file) => file.name + ':' + (file.text || '').length).join(',')")
    check('it is also attached to the message', attached == 'biology notes.txt:38', str(attached))
    read = window.run(f"""{STATE} const {{ availableTools, runTool }} = await import('./js/tools/registry.js');
        const tools = availableTools(state.currentChat);
        return (await runTool(tools, 'list_folder', {{}})) + (await runTool(tools, 'read_file', {{ path: 'biology notes.txt' }}));""")
    check('the model can list the folder and read the file', 'biology notes.txt' in read and 'Photosynthesis turns' in read, read)
    window.run(f"""{STATE} const {{ showPendingFiles }} = await import('./js/attachments.js');
        state.pendingFiles = []; showPendingFiles(); return 1;""")


def test_outside(window):
    print('--- New chat outside a project')
    window.click('#newChatButton')
    check('"New chat" starts a chat in no project', window.run(READ_CHAT_PROJECT) == '(none)')
    check('the project now says it has no chats', window.run(READ_GROUP) == '0|No chats yet', window.run(READ_GROUP))
    tools = window.run(READ_TOOLS)
    check('no file tools, and web tools do not ask', 'read_file' not in tools and tools.endswith('asks=false'), tools)


def test_moving(window):
    print('--- The "Move to a project" window')

    def move_to(project):
        return window.run(f"""{STATE} const {{ moveChat }} = await import('./js/projects.js');
            moveChat(state.currentChat);
            const choices = [...document.getElementById('moveProject').options].map((option) => option.value || '(none)').join(',');
            document.getElementById('moveProject').value = '{project}';
            document.getElementById('moveDialog').close('move');
            await new Promise((resolve) => setTimeout(resolve, 100));
            return choices;""")

    check('it lists "No project" and the projects', move_to(NAME) == f'(none),{NAME}')
    check('a chat can be moved into a project', window.run(READ_CHAT_PROJECT) == NAME and window.run(READ_GROUP) == '1|')
    move_to('')
    check('and taken out again', window.run(READ_CHAT_PROJECT) == '(none)')


def test_folding(window):
    print('--- Folding a project, and "View all"')
    window.click('#projectList .project-heading')
    check('clicking the heading folds the chats away', window.run(READ_GROUP) == '0|')
    window.click('#projectList .project-heading')
    check('clicking again shows them', window.run(READ_GROUP) == '0|No chats yet')
    # 12 chats that exist only in the page (never saved)
    window.run(f"""{STATE} const {{ showChatList }} = await import('./js/chat-list.js');
        for (let i = 0; i < 12; i++) state.chats.push({{ id: i + 1, title: 'Lecture ' + i, project: '{NAME}', msgs: [] }});
        showChatList(); return 1;""")
    check('10 chats and "View all" at first', window.run(READ_GROUP) == '10|View all', window.run(READ_GROUP))
    window.click('.project-note.view-all')
    check('"View all" shows all 12', window.run(READ_GROUP) == '12|Show less', window.run(READ_GROUP))
    window.run(f"""{STATE} const {{ showChatList }} = await import('./js/chat-list.js');
        state.chats = state.chats.filter((chat) => !(chat.id <= 12)); showChatList(); return 1;""")


def test_deleting(studio, window, projects):
    print('--- Deleting the project')
    window.click('#projectList .project-heading [data-action=delete]')
    check('it is gone from the left', wait_until_group(window, 'missing'))
    check('it asked first', len(window.dialogs) == 2 and 'trash' in window.dialogs[-1].lower(), str(window.dialogs))
    check('its folder is in the trash', not (projects / NAME).exists() and (studio.trash / NAME / 'biology notes.txt').is_file())


with TestStudio() as studio:
    studio.add_fake_engine()
    server = studio.start('Llama Chat')
    projects = server.folder / 'Projects'
    window = studio.open_window('Llama Chat')
    window.wait_for(f'{STATE} return Boolean(state.currentChat)')

    test_making(window, projects)
    test_adding_file(window, projects)
    test_outside(window)
    test_moving(window)
    test_folding(window)
    test_deleting(studio, window, projects)

finish()
