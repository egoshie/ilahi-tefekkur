'use strict';

const js = require('@eslint/js');
const globals = require('globals');
const google = require('eslint-config-google');

// ESLint 9 removed the two built-in JSDoc rules used by the Google preset.
const style = {...google.rules};
delete style['require-jsdoc'];
delete style['valid-jsdoc'];

module.exports = [
  js.configs.recommended,
  {
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: 'commonjs',
      globals: globals.node,
    },
    rules: {
      ...style,
      'indent': ['error', 2, {CallExpression: {arguments: 1}}],
      'max-len': ['error', {code: 100}],
      'no-restricted-globals': ['error', 'name', 'length'],
      'prefer-arrow-callback': 'error',
      'operator-linebreak': ['error', 'after', {overrides: {'?': 'before', ':': 'before'}}],
      'quotes': ['error', 'single', {allowTemplateLiterals: true}],
    },
  },
];
