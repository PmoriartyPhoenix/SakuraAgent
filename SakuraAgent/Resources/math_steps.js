// Wraps the mathsteps library: prints one line of JSON describing the
// intermediate steps (distribute, FOIL, collect like terms, ...) of a problem.
//
//   node math_steps.js <node_modules directory> <kind> <expression>
//
// `kind` is "arithmetic", "expression" or "equation". The expression is plain
// data from argv — it is parsed by mathsteps, never evaluated as JavaScript.
'use strict';

const path = require('path');

// Turns mathsteps' SCREAMING_SNAKE change types into readable text.
function readableRule(changeType) {
  const words = String(changeType || 'step').toLowerCase().replace(/_/g, ' ');
  return words.charAt(0).toUpperCase() + words.slice(1);
}

function describeStep(step) {
  const from = step.oldEquation ? step.oldEquation.ascii() : String(step.oldNode);
  const to = step.newEquation ? step.newEquation.ascii() : String(step.newNode);
  return {
    rule: readableRule(step.changeType),
    from: from,
    to: to,
    substeps: (step.substeps || []).map(describeStep),
  };
}

function main() {
  const [modulesDirectory, kind, expression] = process.argv.slice(2);
  if (!modulesDirectory || !kind || !expression) {
    throw new Error('usage: math_steps.js <node_modules> <kind> <expression>');
  }
  const mathsteps = require(path.join(modulesDirectory, 'mathsteps'));
  const steps = kind === 'equation'
    ? mathsteps.solveEquation(expression)
    : mathsteps.simplifyExpression(expression);
  console.log(JSON.stringify({ ok: true, steps: steps.map(describeStep) }));
}

try {
  main();
} catch (error) {
  console.log(JSON.stringify({ ok: false, error: String(error && error.message || error) }));
}
