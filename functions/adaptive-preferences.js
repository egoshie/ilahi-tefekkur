'use strict';

function validatePreferences(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      !['detail,format', 'answerLanguage,detail,format,learning']
        .includes(Object.keys(data).sort().join(',')) ||
      !['brief', 'balanced', 'detailed'].includes(data.detail) ||
      !['paragraphs', 'steps'].includes(data.format)) {
    throw new TypeError('Invalid preferences');
  }
  const result = {detail: data.detail, format: data.format};
  if (Object.hasOwn(data, 'answerLanguage')) {
    if (!['app', 'tr', 'en', 'ar'].includes(data.answerLanguage) ||
        !['balanced', 'examples', 'concepts'].includes(data.learning)) {
      throw new TypeError('Invalid preferences');
    }
    return {...result, answerLanguage: data.answerLanguage, learning: data.learning};
  }
  return result;
}

module.exports = {validatePreferences};
