import { execFile, execFileSync } from "node:child_process"
import { homedir } from "node:os"
import { join } from "node:path"
import { Plugin } from "@opencode/plugin/tui"

type AgentState = "working" | "waiting" | "done" | "error" | "idle"

const SCRIPT_PATH = join(process.env.XDG_CONFIG_HOME || join(homedir(), ".config"), "tmux", "agent-status.sh")
const MAX_TERMINAL_ENTRIES = 64

function isRunningStatus(status: unknown): boolean {
  if (typeof status === "string") {
    return status === "running" || status === "busy" || status === "retry"
  }
  if (!status || typeof status !== "object") return false
  const type = (status as { type?: unknown }).type
  return type === "busy" || type === "retry" || type === "running"
}

export default Plugin.define({
  id: "local.tmux-status",
  setup(context) {
    const paneId = process.env.TMUX_PANE
    if (!process.env.TMUX || !paneId) return

    const runningSessions = new Set<string>()
    const pendingPermissions = new Map<string, Set<string>>()
    const pendingForms = new Map<string, Set<string>>()
    const terminalBySession = new Map<string, "done" | "error">()

    let trackedSessionId: string | undefined
    let lastSentState: AgentState | undefined
    let pendingRouteCheck: ReturnType<typeof setTimeout> | undefined

    const addToMapSet = (map: Map<string, Set<string>>, key: string, value: string) => {
      let set = map.get(key)
      if (!set) {
        set = new Set<string>()
        map.set(key, set)
      }
      set.add(value)
    }

    const removeFromMapSet = (map: Map<string, Set<string>>, key: string, value: string) => {
      const set = map.get(key)
      if (!set) return
      set.delete(value)
      if (set.size === 0) map.delete(key)
    }

    const setTerminalState = (sessionId: string, state: "done" | "error") => {
      terminalBySession.delete(sessionId)
      terminalBySession.set(sessionId, state)
      if (terminalBySession.size > MAX_TERMINAL_ENTRIES) {
        const oldest = terminalBySession.keys().next().value
        if (oldest) terminalBySession.delete(oldest)
      }
    }

    const getLocation = () => context.location ?? context.data.location.default()

    const getActiveSessionId = (): string | undefined => {
      try {
        const route = context.ui.router.current() as { type?: string; sessionID?: string } | undefined
        if (route?.type === "session" && typeof route.sessionID === "string") {
          return route.sessionID
        }
      } catch {
        // Ignore transient router read errors during startup/shutdown.
      }
      return undefined
    }

    const getFamilyIds = (sessionId: string): string[] => {
      try {
        const fam = context.data.session.family(sessionId)
        if (Array.isArray(fam) && fam.length > 0) return fam
      } catch {
        // Fallback to the session itself.
      }
      return [sessionId]
    }

    const sendState = (next: AgentState, force = false) => {
      if (!force && next === lastSentState) return
      lastSentState = next
      execFile(SCRIPT_PATH, ["set", paneId, next], { timeout: 3000 }, () => {})
    }

    const clearSync = () => {
      lastSentState = undefined
      try {
        execFileSync(SCRIPT_PATH, ["clear", paneId], { timeout: 1500, stdio: "ignore" })
      } catch {
        // Best-effort cleanup on exit.
      }
    }

    const computeState = (sessionId: string | undefined): AgentState => {
      if (!sessionId) return "idle"
      const familyIds = getFamilyIds(sessionId)
      const location = getLocation()

      for (const id of familyIds) {
        if ((pendingPermissions.get(id)?.size ?? 0) > 0) return "waiting"
        if ((pendingForms.get(id)?.size ?? 0) > 0) return "waiting"
        try {
          if ((context.data.session.permission.list(id)?.length ?? 0) > 0) return "waiting"
          if ((context.data.session.form.list(id, location)?.length ?? 0) > 0) return "waiting"
        } catch {
          // Ignore store lookup failures.
        }
      }

      for (const id of familyIds) {
        if (runningSessions.has(id)) return "working"
        try {
          if (isRunningStatus(context.data.session.status(id))) return "working"
        } catch {
          // Ignore store lookup failures.
        }
      }

      return terminalBySession.get(sessionId) ?? "idle"
    }

    const sync = (force = false) => {
      const activeId = getActiveSessionId()
      if (activeId !== trackedSessionId) {
        trackedSessionId = activeId
        if (activeId) terminalBySession.delete(activeId)
      }
      sendState(computeState(activeId), force)
    }

    const scheduleSync = (force = false) => {
      queueMicrotask(() => sync(force))
    }

    const scheduleRouteRecheck = () => {
      if (pendingRouteCheck) clearTimeout(pendingRouteCheck)
      pendingRouteCheck = setTimeout(() => {
        pendingRouteCheck = undefined
        sync()
      }, 60)
      if (typeof pendingRouteCheck.unref === "function") pendingRouteCheck.unref()
    }

    const unsubscribers = [
      context.data.on("session.execution.started", (event) => {
        const id = event.data.sessionID
        runningSessions.add(id)
        terminalBySession.delete(id)
        sync()
        // Handle first prompt sent from Home where router updates right after start.
        scheduleRouteRecheck()
      }),

      context.data.on("session.status", (event) => {
        const id = event.data.sessionID
        if (isRunningStatus(event.data.status)) {
          runningSessions.add(id)
          terminalBySession.delete(id)
        } else {
          runningSessions.delete(id)
        }
        scheduleSync()
      }),

      context.data.on("session.execution.succeeded", (event) => {
        const id = event.data.sessionID
        runningSessions.delete(id)
        setTerminalState(id, "done")
        scheduleSync(id === getActiveSessionId())
      }),

      context.data.on("session.idle", (event) => {
        const id = event.data.sessionID
        const wasRunning = runningSessions.delete(id)
        if (wasRunning && !terminalBySession.has(id)) {
          setTerminalState(id, "done")
          scheduleSync(id === getActiveSessionId())
        } else {
          scheduleSync()
        }
      }),

      context.data.on("session.execution.failed", (event) => {
        const id = event.data.sessionID
        runningSessions.delete(id)
        setTerminalState(id, "error")
        scheduleSync(id === getActiveSessionId())
      }),

      context.data.on("session.execution.interrupted", (event) => {
        const id = event.data.sessionID
        runningSessions.delete(id)
        pendingPermissions.delete(id)
        pendingForms.delete(id)
        terminalBySession.delete(id)
        scheduleSync()
      }),

      context.data.on("session.created", () => {
        scheduleRouteRecheck()
      }),

      context.data.on("session.deleted", (event) => {
        const id = event.data.sessionID
        runningSessions.delete(id)
        pendingPermissions.delete(id)
        pendingForms.delete(id)
        terminalBySession.delete(id)
        scheduleSync()
      }),

      context.data.on("session.viewed", () => {
        scheduleSync()
      }),

      context.data.on("permission.asked", (event) => {
        addToMapSet(pendingPermissions, event.data.sessionID, event.data.id)
        sync()
      }),

      context.data.on("permission.replied", (event) => {
        removeFromMapSet(pendingPermissions, event.data.sessionID, event.data.requestID)
        scheduleSync()
      }),

      context.data.on("form.created", (event) => {
        const form = event.data.form
        if (form?.sessionID && form?.id) {
          addToMapSet(pendingForms, form.sessionID, form.id)
        }
        sync()
      }),

      context.data.on("form.replied", (event) => {
        removeFromMapSet(pendingForms, event.data.sessionID, event.data.id)
        scheduleSync()
      }),

      context.data.on("form.cancelled", (event) => {
        removeFromMapSet(pendingForms, event.data.sessionID, event.data.id)
        scheduleSync()
      }),
    ]

    const onExit = () => clearSync()
    process.on("exit", onExit)

    sync()

    return () => {
      if (pendingRouteCheck) clearTimeout(pendingRouteCheck)
      process.off("exit", onExit)
      for (const stop of unsubscribers) stop()
      clearSync()
    }
  },
})
