import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRules, createStore, GameSession, horsePose, stars, clock, dropCandidate, overFrame } from '../src/rules.js';

const data = JSON.parse(fs.readFileSync(new URL('../shared/game-data.json', import.meta.url), 'utf8'));
const rules = createRules(data);

const memoryBacking = () => {
  const values = new Map();
  return { getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, String(value)), removeItem: key => values.delete(key) };
};
const newSession = (backing = memoryBacking()) => {
  let clockMs = 0;
  const session = new GameSession(rules, createStore(backing), () => clockMs, () => 1000);
  return { session, backing, advance: ms => { clockMs += ms; } };
};

const scenarios = JSON.parse(fs.readFileSync(new URL('../shared/session-scenarios.json', import.meta.url), 'utf8'));
assert.equal(scenarios.schemaVersion, 1);
for (const scenario of scenarios.scenarios) {
  test(`shared session: ${scenario.id}`, () => {
    const { session, advance } = newSession();
    const original = rules.levels.find(item => item.id === scenario.level);
    const level = scenario.openEndpoints ? { ...original, start: '', finish: '', solveEndpoints: true } : original;
    if (scenario.fixture) {
      assert.equal(scenario.fixture, 'solution-pieces');
      session.store.save(level.id, { placed: level.solution });
    }
    session.start(level);
    for (const action of scenario.actions) {
      switch (action.op) {
        case 'advance': advance(action.ms); break;
        case 'pause': session.enterBackground(); break;
        case 'resume': session.enterForeground(); break;
        case 'hint': session.hint(); break;
        case 'undo': session.undo(); break;
        case 'choose-start': session.chooseEndpoint(action.letter, false); break;
        case 'choose-finish': session.chooseEndpoint(action.letter, true); break;
        case 'select': session.select(action.id); break;
        case 'rotate': session.rotate(action.turns); break;
        case 'place': session.place(action.x, action.y); break;
        case 'clear-progress': session.clearAllProgress(); break;
        case 'check-run': advance(250); session.beginRunIfSolved(); break;
        case 'finish-run': session.finishRun(); break;
        default: assert.fail(`unsupported action ${action.op}`);
      }
    }
    const actual = {
      moves: session.moves, hints: session.hints, millis: session.time(),
      start: session.chosenStart, finish: session.chosenFinish, rotation: session.rotation,
      placed: session.placed.length, running: session.running, scores: session.store.scores(level.id).length,
      solved: session.solved(level.id), inProgress: session.inProgress(level.id),
      board: session.placed, endpointPairs: session.endpointRoutes().length,
    };
    for (const [field, expected] of Object.entries(scenario.expect)) assert.deepEqual(actual[field], expected, field);
  });
}

test('every level solution traces into a full route through its sequence', () => {
  assert.equal(rules.levels.length, 80);
  for (const level of rules.levels) {
    const route = rules.trace(level, level.solution, level.solutionStart, level.solutionFinish);
    assert.ok(route?.length, `level ${level.id} solution traces`);
    assert.ok(level.solution.every(p => rules.fits(p)), `level ${level.id} fits the board`);
    assert.equal(rules.hasOverlap(level.solution), false, `level ${level.id} has no overlaps`);
  }
});

test('horse jumps peak at the rail in both travel directions', () => {
  const level = rules.levels[64];
  const route = rules.trace(level, level.solution, level.solutionStart, level.solutionFinish);
  const directions = new Set();
  for (const step of route.filter(step => step.jump !== null)) {
    const road = rules.road(step), forward = step.from === road.from;
    directions.add(forward);
    const center = forward ? road.jumpAt : 1 - road.jumpAt;
    assert.ok(horsePose(rules, [step], center - .05).jumpPhase < .5);
    assert.equal(horsePose(rules, [step], center).jump, 1);
    assert.ok(horsePose(rules, [step], center + .05).jumpPhase > .5);
  }
  assert.equal(directions.size, 2);
});

test('rotation keeps pieces inside the 5 x 4 board', () => {
  assert.deepEqual(rules.dimensions(0), [2, 1]);
  assert.deepEqual(rules.dimensions(1), [1, 2]);
  const corner = rules.turnedInside({ id: 1, x: 3, y: 3, r: 0 }, 1);
  assert.ok(rules.fits(corner));
  assert.equal(rules.fits({ id: 1, x: 4, y: 0, r: 0 }), false);
  assert.ok(rules.fits(rules.initialPlacement({ id: 1, x: 4, y: 0, r: 0 })));
});

test('hints alone solve every level and start the run once', () => {
  for (const level of rules.levels) {
    const { session } = newSession();
    session.start(level);
    for (let i = 0; i < level.solution.length + 2; i++) session.hint();
    assert.ok(session.beginRunIfSolved(), `level ${level.id} runs`);
    assert.equal(session.beginRunIfSolved(), false);
    session.finishRun();
    assert.equal(session.screen, 'win');
    assert.equal(session.store.scores(level.id).length, 1);
  }
});

test('open-endpoint levels run as soon as the board allows only one start and finish', () => {
  const open = rules.levels.filter(level => level.solveEndpoints);
  assert.equal(open.length, 16);
  for (const level of open) {
    const { session } = newSession();
    session.start(level);
    for (const piece of level.solution.slice(0, -1)) session.placePiece({ ...piece });
    assert.equal(session.beginRunIfSolved(), false, `level ${level.id} waits for the last piece`);
    session.placePiece({ ...level.solution.at(-1) });
    assert.equal(session.hints, 0);
    assert.ok(session.beginRunIfSolved(), `level ${level.id} runs without picking endpoints`);
    assert.equal(session.chosenStart, level.solutionStart);
    assert.equal(session.chosenFinish, level.solutionFinish);
  }
});

test('a manually chosen endpoint that contradicts the board blocks the run', () => {
  const level = rules.levels.find(l => l.solveEndpoints);
  const { session } = newSession();
  session.start(level);
  const wrong = [...rules.gates.keys()].find(gate => gate !== level.solutionStart);
  session.chooseEndpoint(wrong, false);
  for (const piece of level.solution) session.placePiece({ ...piece });
  assert.equal(session.beginRunIfSolved(), false);
  session.chooseEndpoint(level.solutionStart, false);
  assert.ok(session.beginRunIfSolved());
});

test('progress survives a reload and garbage storage is ignored', () => {
  const { session, backing, advance } = newSession();
  session.start(rules.levels[2]);
  session.hint();
  advance(1500);
  session.pause();
  const reloaded = newSession(backing).session;
  reloaded.start(rules.levels[2]);
  assert.equal(reloaded.placed.length, 1);
  assert.equal(reloaded.hints, 1);
  assert.equal(reloaded.time(), 1500);
  const broken = memoryBacking();
  broken.setItem('racingclub.web.v1', '{"progress":[1],"scores":{"3":[{"level":3,"millis":-1}]},"turnMode":"SIDEWAYS"}');
  const store = createStore(broken);
  assert.equal(store.load(3), null);
  assert.deepEqual(store.scores(3), []);
  assert.equal(store.turnMode, 'BOTH');
});

test('legacy progress migrates once without turning historical scores into completion', () => {
  const backing = memoryBacking();
  const score = { level: 5, millis: 600, moves: 8, hints: 1 };
  backing.setItem('racingclub.web.v1', JSON.stringify({
    progress: { 1: { finished: true }, 2: { placed: [{}] }, 65: { start: 'A', elapsed: 1500, updatedAt: 12 } },
    completed: { 3: true }, scores: { 5: [score] }, turnMode: 'COUNTERCLOCKWISE',
  }));
  const { session } = newSession(backing);
  assert.equal(JSON.parse(backing.getItem('racingclub.web.v2')).version, 2);
  assert.equal(session.solved(1), true);
  assert.equal(session.solved(3), true);
  assert.equal(session.solved(5), false);
  assert.equal(session.inProgress(2), false);
  assert.equal(session.recommendedLevel().id, 65);
  session.start(rules.levels[64]);
  assert.equal(session.time(), 1500);
  assert.equal(session.startGate, 'A');
  session.clearAllProgress();
  const restored = newSession(backing).session;
  assert.equal(restored.solved(1), false);
  assert.deepEqual(restored.best(5), score);
  assert.equal(restored.turnMode, 'COUNTERCLOCKWISE');
});

test('failed migration retains the original and can be retried', () => {
  const backing = memoryBacking();
  const legacy = JSON.stringify({ completed: { 3: true } });
  backing.setItem('racingclub.web.v1', legacy);
  for (const setItem of [() => { throw new Error('quota'); }, () => {}, key => backing.setItem(key, '{truncated')]) {
    const store = createStore({ ...backing, setItem });
    assert.equal(store.completed(3), true);
    assert.equal(store.savedLocally, false);
    assert.equal(backing.getItem('racingclub.web.v1'), legacy);
  }
  assert.equal(createStore(backing).completed(3), true);
});

test('invalid boards and gate choices do not replace a valid resume target', () => {
  const { session } = newSession();
  session.store.save(3, { placed: rules.levels[2].solution.slice(0, 1), updatedAt: 1 });
  session.store.save(4, { placed: [{ id: 1, x: 999, y: 0, r: 0 }], start: 'A', updatedAt: 3 });
  session.store.save(76, { finish: 'Z', updatedAt: 4 });
  assert.equal(session.recommendedLevel().id, 3);
  session.start(rules.levels[2]);
  session.placePiece(session.placed[0]);
  assert.equal(session.moves, 0);
});

test('independent runs rank first and only one score is committed per run', () => {
  const { session, backing, advance } = newSession();
  for (let attempt = 0; attempt < 12; attempt++) {
    session.start(rules.levels[0]);
    advance(100 + attempt);
    if (attempt === 11) session.place(0, 3);
    else session.hint();
    assert.equal(session.beginRunIfSolved(), true);
    session.showDialog('help');
    assert.equal(session.dialog, '');
    session.finishRun();
    session.finishRun();
  }
  assert.equal(session.winSummary().tag, '新纪录');
  const records = createStore(backing).scores(1);
  assert.equal(records.length, 10);
  assert.equal(records[0].millis, 111);
  assert.equal(records[1].millis, 100);
});

test('recommendations resume the most recent puzzle within the chosen difficulty', () => {
  const { session, backing } = newSession();
  let date = 100;
  session.wallClock = () => date++;
  assert.equal(session.recommendedLevel('pundit').id, 65);
  session.start(rules.levels[2]);
  session.hint();
  session.start(rules.levels[6]);
  session.hint();
  session.start(rules.levels[79]);
  session.chooseEndpoint('A', false);
  session.home();
  const restored = newSession(backing).session;
  assert.equal(restored.selectedDifficultyId, 'pundit');
  assert.equal(restored.recommendedLevel('pundit').id, 80);
  assert.equal(restored.recommendedLevel('starter').id, 7);
  assert.equal(restored.recommendedLevel('expert').id, 33);
});

test('clearing progress resets completion without losing the best time or settings', () => {
  const { session, backing, advance } = newSession();
  session.chooseTurnMode('CLOCKWISE');
  session.start(rules.levels[0]);
  advance(1200);
  session.hint();
  assert.ok(session.beginRunIfSolved());
  session.finishRun();
  session.home();
  assert.equal(session.recommendedLevel('starter').id, 2);
  session.clearAllProgress();
  const restored = newSession(backing).session;
  assert.equal(restored.solved(1), false);
  assert.equal(restored.best(1).millis, 1200);
  assert.equal(restored.recommendedLevel('starter').id, 1);
  assert.equal(restored.turnMode, 'CLOCKWISE');
});

test('undo, reset and dialogs keep the clock and history consistent', () => {
  const { session, advance } = newSession();
  session.start(rules.levels[0]);
  session.hint();
  session.undo();
  assert.equal(session.placed.length, 0);
  assert.equal(session.hints, 1);
  advance(500);
  session.showDialog('help');
  advance(10000);
  session.closeDialog();
  assert.equal(session.time(), 500);
  session.hint();
  session.reset();
  assert.equal(session.placed.length, 0);
});

test('backgrounding pauses the clock and blocks the automatic run', () => {
  const { session, advance } = newSession();
  const level = rules.levels[0];
  session.start(level);
  for (const piece of level.solution) session.hint();
  session.enterBackground();
  advance(5000);
  assert.equal(session.beginRunIfSolved(), false);
  session.enterForeground();
  assert.ok(session.beginRunIfSolved());
});

test('scoring helpers and drag drop mapping', () => {
  assert.equal(stars(0, 5), 3);
  assert.equal(stars(2, 5), 2);
  assert.equal(stars(3, 5), 1);
  assert.equal(clock(61234), '01:01.23');
  assert.deepEqual(dropCandidate({ id: 1, x: 0, y: 0, r: 0 }, [2.4, 1.4], [1, .5]), { id: 1, x: 1, y: 1, r: 0 });
  assert.equal(overFrame([6, 1]), false);
  assert.equal(overFrame([2, 2]), true);
});
