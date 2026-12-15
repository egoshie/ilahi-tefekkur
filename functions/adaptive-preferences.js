'use strict';

function validatePreferences(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      Object.keys(data).sort().join(',') !== 'detail,format' ||
      !['brief', 'balanced', 'detailed'].includes(data.detail) ||
      !['paragraphs', 'steps'].includes(data.format)) {
    throw new TypeError('Invalid preferences');
  }
  return {detail: data.detail, format: data.format};
}

module.exports = {validatePreferences};
