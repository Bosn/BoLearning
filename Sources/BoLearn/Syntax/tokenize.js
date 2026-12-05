(function () {
    const aliases = new Map([
        ['c++', 'cpp'], ['c#', 'csharp'], ['golang', 'go'], ['node', 'javascript'], ['zsh', 'bash']
    ]);
    const roles = new Map(Object.entries({
        keyword: 'keyword', control: 'keyword', directive: 'keyword', atrule: 'keyword',
        string: 'string', char: 'string', 'attr-value': 'string', regex: 'string', url: 'string', inserted: 'string',
        'class-name': 'type', builtin: 'type', namespace: 'type', tag: 'type',
        function: 'function', 'function-variable': 'function', property: 'function', 'attr-name': 'function',
        selector: 'function', annotation: 'function', decorator: 'function',
        number: 'literal', boolean: 'literal', constant: 'literal', symbol: 'literal', entity: 'literal', deleted: 'literal',
        comment: 'comment', prolog: 'comment', doctype: 'comment',
        operator: 'operator', important: 'operator'
    }));

    function append(spans, token, inheritedRole) {
        if (typeof token === 'string') {
            if (!token) return;
            const previous = spans[spans.length - 1];
            if (previous && previous[0] === inheritedRole) {
                previous[1] += token;
            } else {
                spans.push([inheritedRole, token]);
            }
            return;
        }

        const tokenAliases = [].concat(token.alias || []);
        const role = roles.get(token.type) || tokenAliases.map(alias => roles.get(alias)).find(Boolean) || inheritedRole;
        if (Array.isArray(token.content)) {
            for (const child of token.content) append(spans, child, role);
        } else {
            append(spans, token.content, role);
        }
    }

    return function (label, source) {
        const language = aliases.get(label) || label;
        const grammar = Prism.languages[language];
        if (!Object.prototype.hasOwnProperty.call(Prism.languages, language) || typeof grammar !== 'object') return [];

        // Follow Prism.highlight's token hooks for JSX and embedded grammars without generating HTML.
        const env = { code: source, grammar, language };
        Prism.hooks.run('before-tokenize', env);
        env.tokens = Prism.tokenize(env.code, env.grammar);
        Prism.hooks.run('after-tokenize', env);

        const spans = [];
        for (const token of env.tokens) append(spans, token, '');
        return spans.some(span => span[0]) ? spans : [];
    };
})();
