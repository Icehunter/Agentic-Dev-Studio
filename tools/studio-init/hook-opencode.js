import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

const runtime = fileURLToPath(new URL("../../.studio/hooks/runtime.py", import.meta.url));
const fileTools = new Set(["write", "edit", "apply_patch", "patch"]);
const checkedTools = new Set([...fileTools, "read", "bash", "shell", "powershell"]);
const subagentTools = new Set(["task", "subagent"]);

async function invoke(event, directory, sessionID, fields = {}) {
  const payload = {
    hook_event_name: event, cwd: directory, session_id: sessionID, ...fields,
  };
  if (process.platform === "win32") {
    try {
      return await invokePython("py.exe", ["-3", "-X", "utf8"], directory, payload);
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
      return invokePython("python.exe", ["-X", "utf8"], directory, payload);
    }
  }
  return invokePython("python3", [], directory, payload);
}

function invokePython(executable, options, directory, payload) {
  return new Promise((resolve, reject) => {
    const child = spawn(executable, [...options, runtime, "opencode"], {
      cwd: directory,
      stdio: ["pipe", "pipe", "pipe"],
      windowsHide: true,
    });
    let stdout = "";
    let stderr = "";
    child.stdout.setEncoding("utf8").on("data", (chunk) => { stdout += chunk; });
    child.stderr.setEncoding("utf8").on("data", (chunk) => { stderr += chunk; });
    child.on("error", reject);
    child.stdin.on("error", reject);
    child.on("close", (code) => {
      if (code !== 0) {
        reject(new Error(stderr.trim() || `Studio hook exited ${code}`));
        return;
      }
      try {
        resolve(JSON.parse(stdout));
      } catch (error) {
        reject(error);
      }
    });
    child.stdin.end(JSON.stringify(payload));
  });
}

function callbacks(directory) {
  const sessions = new Set();
  const compacted = new Set();
  const pending = new Map();

  function warn(sessionID, message) {
    if (sessionID && message) {
      pending.set(sessionID, [pending.get(sessionID), message].filter(Boolean).join("\n\n"));
    }
  }

  async function invokeForSession(event, sessionID, fields) {
    try {
      return await invoke(event, directory, sessionID, fields);
    } catch (error) {
      return { warnings: `Studio hook ${event} failed: ${error.message}` };
    }
  }

  async function lifecycle(event, sessionID, fields) {
    const { warnings } = await invokeForSession(event, sessionID, fields);
    warn(sessionID, warnings);
  }

  async function context(sessionID) {
    if (!sessionID) return undefined;
    const afterCompaction = compacted.delete(sessionID);
    if (!sessions.has(sessionID) || afterCompaction) {
      sessions.add(sessionID);
      await lifecycle("SessionStart", sessionID, { source: afterCompaction ? "compact" : "startup" });
    }
    const message = pending.get(sessionID);
    pending.delete(sessionID);
    return message;
  }

  async function compact(sessionID) {
    if (!sessionID) return;
    await lifecycle("PreCompact", sessionID);
    compacted.add(sessionID);
  }

  async function before(tool, sessionID, input, callID) {
    if (subagentTools.has(tool)) {
      await lifecycle("SubagentStart", sessionID, {
        agent_type: input?.agent ?? input?.subagent_type,
        agent_id: callID,
      });
    }
    if (!checkedTools.has(tool)) return;
    const { blocked, warnings } = await invokeForSession("PreToolUse", sessionID, {
      tool_name: tool, tool_input: input,
    });
    warn(sessionID, warnings);
    if (blocked) throw new Error(blocked);
  }

  async function after(tool, sessionID, input, callID) {
    // V2 subagent tools return when a child is queued, before it writes artifacts.
    // Its portable skill checks explicitly after observing child completion.
    if (tool === "task" && !input?.background) {
      const { warnings } = await invokeForSession("SubagentStop", sessionID, {
        agent_type: input?.agent ?? input?.subagent_type,
        agent_id: callID,
        agent_prompt: input?.prompt,
      });
      return warnings;
    }
    if (!fileTools.has(tool)) return undefined;
    const { blocked, warnings } = await invokeForSession("PostToolUse", sessionID, {
      tool_name: tool, tool_input: input,
    });
    return [warnings, blocked].filter(Boolean).join("\n\n");
  }

  function stop(sessionID) {
    return lifecycle("Stop", sessionID);
  }

  async function notify(sessionID, type, getSession) {
    if (process.env.STUDIO_DESKTOP_NOTIFICATIONS !== "1" || !sessionID) return;
    const session = await getSession(sessionID).catch(() => undefined);
    if (!session || session.parentID || compacted.has(sessionID)) return;
    const location = session.location?.directory ?? session.directory;
    if (location && location !== directory) return;
    await invokeForSession("Notification", sessionID, { notification_type: type });
  }

  return { before, after, compact, context, stop, notify };
}

export default {
  id: "studio-hooks",

  async setup(ctx) {
    const directory = ctx.location.directory;
    const hooks = callbacks(directory);
    await ctx.tool.hook("execute.before", (event) =>
      hooks.before(event.tool, event.sessionID, event.input, event.id));
    await ctx.tool.hook("execute.after", async (event) => {
      if (event.status !== "completed") return;
      const message = await hooks.after(event.tool, event.sessionID, event.input, event.id);
      if (!message) return;
      const content = Array.isArray(event.result.content)
        ? [...event.result.content, { type: "text", text: message }]
        : [event.result.content ?? event.result.output, message].filter(Boolean).join("\n\n");
      event.result = { ...event.result, content };
    });
    await ctx.session.hook("context", async (event) => {
      const message = await hooks.context(event.sessionID);
      if (message) event.system.push({ type: "text", text: message });
    });
    await ctx.session.hook("compaction", ({ sessionID }) => hooks.compact(sessionID));

    const controller = new AbortController();
    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({
          types: ["session.execution.succeeded", "permission.asked"], signal: controller.signal,
        })) {
          if (event.location?.directory && event.location.directory !== directory) continue;
          const sessionID = event.data.sessionID;
          const getSession = (id) => ctx.session.get({ sessionID: id });
          if (event.type === "permission.asked") {
            await hooks.notify(sessionID, "permission_prompt", getSession);
          } else {
            await hooks.stop(sessionID);
            await hooks.notify(sessionID, "idle_prompt", getSession);
          }
        }
      } catch (error) {
        if (!controller.signal.aborted) console.warn(`Studio session hooks: ${error.message}`);
      }
    })();
    return () => controller.abort();
  },

  async server({ client, directory }) {
    const hooks = callbacks(directory);
    const getSession = async (id) => (await client.session.get({ path: { id } })).data;
    return {
      "tool.execute.before": (event, output) =>
        hooks.before(event.tool, event.sessionID, output.args, event.callID),
      "tool.execute.after": async (event, output) => {
        const message = await hooks.after(event.tool, event.sessionID, event.args, event.callID);
        if (message) output.output = `${output.output}\n\n${message}`;
      },
      "experimental.chat.system.transform": async ({ sessionID }, output) => {
        const message = await hooks.context(sessionID);
        if (message) output.system.push(message);
      },
      "experimental.session.compacting": ({ sessionID }) => hooks.compact(sessionID),
      event: async ({ event }) => {
        if (event.type === "permission.asked") {
          await hooks.notify(event.properties.sessionID, "permission_prompt", getSession);
        } else if (event.type === "session.idle") {
          await hooks.stop(event.properties.sessionID);
          await hooks.notify(event.properties.sessionID, "idle_prompt", getSession);
        }
      },
    };
  },
};
