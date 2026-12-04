#!/usr/bin/env node
// Bobi Crew — the lead's tools, as a stdio MCP server.
//
// Bobi hands this file to a Crew's lead agent (Claude Code, Codex, Gemini…) in session/new.
// Every member gets the board — crew_board, crew_note — and the lead also hands out work —
// crew_members, crew_assign, crew_wait. Each call goes, as one line of JSON, to Bobi on its Crew
// socket (BOBI_CREW_SOCKET), which runs the members and answers with one line. No dependencies:
// Node's own modules only. MIT, part of Bobi.

import net from 'node:net';
import readline from 'node:readline';

const SOCKET = process.env.BOBI_CREW_SOCKET;
const CREW = process.env.BOBI_CREW_ID;
const TOKEN = process.env.BOBI_CREW_TOKEN;
const MEMBER = process.env.BOBI_CREW_MEMBER;
const IS_LEAD = process.env.BOBI_CREW_ROLE === 'lead';

const BOARD_TOOLS = [
  {
    name: 'crew_board',
    description:
      "Read the Crew's shared board: every task, who did it, its result, and the notes members pinned. " +
      "Read it before building on someone else's work.",
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'crew_note',
    description: 'Pin a short note to the board for the other members: a finding, a decision, where a file is.',
    inputSchema: {
      type: 'object',
      properties: { text: { type: 'string', description: 'One finding, in a sentence or two.' } },
      required: ['text'],
      additionalProperties: false,
    },
  },
];

const LEAD_TOOLS = [
  {
    name: 'crew_members',
    description: 'List the members of this Crew: their name, what they are good at, and whether they are busy.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'crew_assign',
    description:
      'Hand one task to one member. Returns at once with a task id; the member works in the background. ' +
      'Assign several tasks in a row to have members work in parallel, then call crew_wait. ' +
      'Members do not see your conversation: say everything they need to know.',
    inputSchema: {
      type: 'object',
      properties: {
        member: { type: 'string', description: 'The member name, as crew_members lists it.' },
        task: { type: 'string', description: 'What to do and what to hand back.' },
      },
      required: ['member', 'task'],
      additionalProperties: false,
    },
  },
  {
    name: 'crew_wait',
    description: 'Wait until tasks are finished and get their results. Without task_ids, waits for every running task.',
    inputSchema: {
      type: 'object',
      properties: {
        task_ids: { type: 'array', items: { type: 'string' }, description: 'Task ids from crew_assign, e.g. ["t1","t2"].' },
      },
      additionalProperties: false,
    },
  },
];

const TOOLS = IS_LEAD ? [...LEAD_TOOLS, ...BOARD_TOOLS] : BOARD_TOOLS;

function send(message) {
  process.stdout.write(JSON.stringify({ jsonrpc: '2.0', ...message }) + '\n');
}

function askBobi(tool, args) {
  return new Promise((resolve) => {
    if (!SOCKET || !CREW) return resolve({ isError: true, text: 'Bobi is not reachable (no Crew socket).' });
    const socket = net.createConnection(SOCKET);
    let data = '';
    socket.setEncoding('utf8');
    socket.on('connect', () => socket.write(JSON.stringify({ crew: CREW, token: TOKEN, member: MEMBER, tool, args }) + '\n'));
    socket.on('data', (chunk) => {
      data += chunk;
      const nl = data.indexOf('\n');
      if (nl >= 0) {
        socket.end();
        try { resolve(JSON.parse(data.slice(0, nl))); } catch { resolve({ isError: true, text: 'Bobi answered something unreadable.' }); }
      }
    });
    socket.on('error', (e) => resolve({ isError: true, text: `Bobi is not reachable: ${e.message}` }));
  });
}

readline.createInterface({ input: process.stdin }).on('line', async (line) => {
  let m;
  try { m = JSON.parse(line); } catch { return; }
  const { id, method, params } = m;
  if (id === undefined || id === null) return; // notifications (initialized, cancelled…)
  switch (method) {
    case 'initialize':
      return send({
        id,
        result: {
          protocolVersion: params?.protocolVersion ?? '2025-06-18',
          capabilities: { tools: {} },
          serverInfo: { name: 'bobi-crew', version: '1.0.0' },
        },
      });
    case 'ping':
      return send({ id, result: {} });
    case 'tools/list':
      return send({ id, result: { tools: TOOLS } });
    case 'tools/call': {
      const answer = await askBobi(params?.name, params?.arguments ?? {});
      return send({ id, result: { content: [{ type: 'text', text: String(answer.text ?? '') }], isError: !!answer.isError } });
    }
    default:
      return send({ id, error: { code: -32601, message: `Unknown method ${method}` } });
  }
});
