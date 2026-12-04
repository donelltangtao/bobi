#!/usr/bin/env node
// A stand-in ACP agent for scripts/test-crew.sh. No model, no network: it reads the prompt.
//   "DELEGATE <member>: <task>" lines → calls crew_assign for each (through the MCP server it
//                                        was given), then crew_wait, and says "SUMMARY: …"
//   "ASK"                              → asks permission, then says which option it got
//   "SLOW"                             → works for 5 s unless cancelled
//   a task prompt (编号 tN)            → says "DONE tN"
//   anything else                      → a tool call, then "ECHO: <last line>"
import { spawn } from 'node:child_process';
import readline from 'node:readline';

const send = (m) => process.stdout.write(JSON.stringify({ jsonrpc: '2.0', ...m }) + '\n');
let nextId = 1000;
const waiting = new Map();
const call = (method, params) => new Promise((res) => { const id = nextId++; waiting.set(id, res); send({ id, method, params }); });
let sessionId = null;
let mcp = null;
let cancelled = false;

function startMcp(server) {
  const env = { ...process.env };
  for (const { name, value } of server.env ?? []) env[name] = value;
  const child = spawn(server.command, server.args ?? [], { env, stdio: ['pipe', 'pipe', 'inherit'] });
  const pending = new Map();
  let id = 1;
  readline.createInterface({ input: child.stdout }).on('line', (line) => {
    const m = JSON.parse(line);
    pending.get(m.id)?.(m.result ?? m.error);
    pending.delete(m.id);
  });
  const rpc = (method, params) => new Promise((res) => { const i = id++; pending.set(i, res); child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: i, method, params }) + '\n'); });
  return { rpc, child };
}

const say = (text) => send({ method: 'session/update', params: { sessionId, update: { sessionUpdate: 'agent_message_chunk', content: { type: 'text', text } } } });

async function prompt(text) {
  cancelled = false;
  const task = text.match(/编号 (t\d+)/);
  if (task) {
    let extra = '';
    const note = text.match(/NOTE: (.+)/);
    if (note && mcp) await mcp.rpc('tools/call', { name: 'crew_note', arguments: { text: note[1] } });
    if (text.includes('READBOARD') && mcp) {
      const r = await mcp.rpc('tools/call', { name: 'crew_board', arguments: {} });
      extra = ` SAW[${r.content[0].text.includes('DONE t1') ? 'DONE t1' : 'nothing'}]`;
    }
    say(`DONE ${task[1]}${extra}`);
    return 'end_turn';
  }
  if (text.includes('此前在这个 Crew 里的对话')) say('HISTORY ');
  // Commands come from the user's own message, not from the recap before it.
  const own = text.includes('\n用户：') ? text.slice(text.lastIndexOf('\n用户：')) : text;
  const delegations = [...own.matchAll(/^DELEGATE ([^:]+): (.+)$/gm)];
  if (delegations.length) {
    if (!mcp) { say('NO MCP'); return 'end_turn'; }
    send({ method: 'session/update', params: { sessionId, update: { sessionUpdate: 'tool_call', toolCallId: 'c1', title: 'crew_assign', kind: 'other', status: 'in_progress' } } });
    const assigned = [];
    for (const [, member, t] of delegations) {
      const r = await mcp.rpc('tools/call', { name: 'crew_assign', arguments: { member, task: t } });
      assigned.push(r.content[0].text);
    }
    say(`ASSIGNED ${assigned.join(' | ')}\n`);
    let result = '';
    for (let i = 0; i < 5; i++) {
      const r = await mcp.rpc('tools/call', { name: 'crew_wait', arguments: {} });
      result = r.content[0].text;
      if (!result.includes('Still working')) break;
    }
    say(`SUMMARY: ${result}`);
    return 'end_turn';
  }
  if (own.includes('ASK')) {
    const r = await call('session/request_permission', {
      sessionId,
      toolCall: { toolCallId: 'p1', title: 'Write notes.md', kind: 'edit' },
      options: [
        { optionId: 'yes', name: 'Allow', kind: 'allow_once' },
        { optionId: 'always', name: 'Always allow', kind: 'allow_always' },
        { optionId: 'no', name: 'Reject', kind: 'reject_once' },
      ],
    });
    say(`PERMISSION ${r.outcome.outcome === 'selected' ? r.outcome.optionId : 'cancelled'}`);
    return 'end_turn';
  }
  if (own.includes('SLOW')) {
    for (let i = 0; i < 50 && !cancelled; i++) await new Promise((r) => setTimeout(r, 100));
    say(cancelled ? 'STOPPED' : 'SLOW DONE');
    return cancelled ? 'cancelled' : 'end_turn';
  }
  send({ method: 'session/update', params: { sessionId, update: { sessionUpdate: 'tool_call', toolCallId: 'r1', title: 'Read README.md', kind: 'read', status: 'in_progress' } } });
  send({ method: 'session/update', params: { sessionId, update: { sessionUpdate: 'tool_call_update', toolCallId: 'r1', status: 'completed' } } });
  const last = text.trim().split('\n').pop();
  say('ECHO: ');
  say(last);
  return 'end_turn';
}

readline.createInterface({ input: process.stdin }).on('line', async (line) => {
  const m = JSON.parse(line);
  if (m.id !== undefined && !m.method) { waiting.get(m.id)?.(m.result); waiting.delete(m.id); return; }
  switch (m.method) {
    case 'initialize':
      return send({ id: m.id, result: { protocolVersion: 1, agentInfo: { name: 'mock', title: 'Mock Agent', version: '1' },
        agentCapabilities: { loadSession: !process.env.MOCK_NO_LOAD } } });
    case 'session/load': {
      sessionId = m.params.sessionId;
      const server = (m.params.mcpServers ?? []).find((s) => s.name === 'crew');
      if (server) {
        mcp = startMcp(server);
        await mcp.rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'mock' } });
      }
      say('REPLAYED HISTORY');
      return send({ id: m.id, result: null });
    }
    case 'session/new': {
      sessionId = 'mock-' + Math.random().toString(36).slice(2);
      const server = (m.params.mcpServers ?? []).find((s) => s.name === 'crew');
      if (server) {
        mcp = startMcp(server);
        await mcp.rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'mock' } });
        const list = await mcp.rpc('tools/list', {});
        const lead = server.env.some((e) => e.name === 'BOBI_CREW_ROLE' && e.value === 'lead');
        if (list.tools.length !== (lead ? 5 : 2)) process.stderr.write('mock: wrong tool count\n');
      }
      return send({ id: m.id, result: { sessionId } });
    }
    case 'session/prompt': {
      const text = m.params.prompt.map((b) => b.text ?? '').join('');
      const stopReason = await prompt(text);
      return send({ id: m.id, result: { stopReason } });
    }
    case 'session/cancel':
      cancelled = true;
      return;
    default:
      if (m.id !== undefined) send({ id: m.id, error: { code: -32601, message: 'nope' } });
  }
});
