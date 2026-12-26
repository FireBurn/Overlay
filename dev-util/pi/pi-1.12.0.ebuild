# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

# Generated from package-lock.json by scripts/npm-deps.py
NPM_PKGS="
	@anthropic-ai/sdk@0.129.0
	@anthropic-ai/sdk@0.52.0
	@anthropic-ai/sdk@0.91.1
	@ata-validator/native-linux-arm64-gnu@1.61.3|arm64
	@ata-validator/native-linux-arm64-musl@1.61.3|arm64,elibc_musl
	@ata-validator/native-linux-x64-gnu@1.61.3|amd64
	@ata-validator/native-linux-x64-musl@1.61.3|amd64,elibc_musl
	@aws-sdk/client-bedrock-runtime@3.1127.0
	@aws-sdk/core@3.977.9
	@aws-sdk/credential-provider-env@3.972.70
	@aws-sdk/credential-provider-http@3.972.72
	@aws-sdk/credential-provider-ini@3.973.15
	@aws-sdk/credential-provider-login@3.972.77
	@aws-sdk/credential-provider-node@3.972.82
	@aws-sdk/credential-provider-process@3.972.70
	@aws-sdk/credential-provider-sso@3.973.14
	@aws-sdk/credential-provider-web-identity@3.972.76
	@aws-sdk/eventstream-handler-node@3.972.34
	@aws-sdk/middleware-eventstream@3.972.29
	@aws-sdk/middleware-websocket@3.972.52
	@aws-sdk/nested-clients@3.997.44
	@aws-sdk/signature-v4-multi-region@3.996.46
	@aws-sdk/token-providers@3.1116.0
	@aws-sdk/token-providers@3.1127.0
	@aws-sdk/types@3.974.5
	@aws-sdk/xml-builder@3.972.40
	@aws/lambda-invoke-store@0.3.0
	@babel/code-frame@7.29.17
	@babel/helper-validator-identifier@7.29.17
	@babel/runtime@7.29.10
	@base-ui/react@1.9.0
	@base-ui/utils@0.5.0
	@biomejs/biome@2.3.5
	@biomejs/cli-linux-arm64@2.3.5|arm64
	@biomejs/cli-linux-arm64-musl@2.3.5|arm64
	@biomejs/cli-linux-x64@2.3.5|amd64
	@biomejs/cli-linux-x64-musl@2.3.5|amd64
	@biomejs/wasm-nodejs@2.3.5
	@cfworker/json-schema@4.1.1
	@cloudflare/vitest-plugin@1.11.3
	@cloudflare/workerd-linux-64@1.20261208.1|amd64
	@cloudflare/workerd-linux-arm64@1.20261208.1|arm64
	@cloudflare/workers-types@5.20261208.1
	@codemirror/autocomplete@6.20.4
	@codemirror/commands@6.11.2
	@codemirror/lang-css@6.3.1
	@codemirror/lang-html@6.4.12
	@codemirror/lang-javascript@6.2.5
	@codemirror/lang-markdown@6.5.3
	@codemirror/language@6.13.1
	@codemirror/lint@6.9.8
	@codemirror/state@6.7.6
	@codemirror/streamparser@6.0.0
	@codemirror/view@6.44.3
	@cspotcode/source-map-support@0.8.1
	@cto.af/wtf8@0.0.5
	@earendil-works/design-tokens@0.2.3
	@earendil-works/elanor-code-themes@0.1.1
	@earendil-works/elanor-fonts@0.3.0
	@earendil-works/elanor-icons-react@0.1.0
	@earendil-works/elanor-markdown@0.3.1
	@earendil-works/elanor-react@0.3.3
	@earendil-works/gondolin@0.14.0
	@earendil-works/gondolin-krun-runner-linux-x64@0.14.0|amd64
	@earendil-works/pi-images@0.1.1
	@emnapi/core@2.0.0-beta.2
	@emnapi/runtime@1.11.3
	@emnapi/runtime@2.0.0-beta.2
	@emnapi/wasi-threads@2.2.0
	@esbuild/linux-arm64@0.28.2|arm64
	@esbuild/linux-x64@0.28.2|amd64
	@exodus/bytes@1.16.0
	@floating-ui/core@1.8.0
	@floating-ui/dom@1.8.0
	@floating-ui/react-dom@2.1.9
	@floating-ui/utils@0.2.12
	@google/genai@3.6.1
	@img/colour@1.1.0
	@img/sharp-libvips-linux-arm64@1.3.4|arm64
	@img/sharp-libvips-linux-x64@1.3.4|amd64
	@img/sharp-libvips-linuxmusl-arm64@1.3.4|arm64,elibc_musl
	@img/sharp-libvips-linuxmusl-x64@1.3.4|amd64,elibc_musl
	@img/sharp-linux-arm64@0.35.5|arm64
	@img/sharp-linux-x64@0.35.5|amd64
	@img/sharp-linuxmusl-arm64@0.35.5|arm64,elibc_musl
	@img/sharp-linuxmusl-x64@0.35.5|amd64,elibc_musl
	@img/sharp-wasm32@0.35.5
	@isaacs/nonrecursive-glob-match@1.1.0
	@jridgewell/resolve-uri@3.1.2
	@jridgewell/sourcemap-codec@1.5.5
	@jridgewell/trace-mapping@0.3.9
	@lezer/common@1.5.7
	@lezer/css@1.3.9
	@lezer/highlight@1.2.5
	@lezer/html@1.3.14
	@lezer/javascript@1.5.8
	@lezer/lr@1.4.13
	@lezer/markdown@1.8.3
	@marijn/find-cluster-break@1.0.4
	@napi-rs/wasm-runtime@1.2.6
	@oh-my-pi/omptype@18.13.3
	@oxc-project/types@0.154.0
	@oxc-project/types@0.156.0
	@poppinss/colors@4.1.6
	@poppinss/dumper@0.6.5
	@poppinss/exception@1.2.3
	@protobufjs/aspromise@1.1.2
	@protobufjs/base64@1.1.2
	@protobufjs/codegen@2.0.5
	@protobufjs/eventemitter@1.1.1
	@protobufjs/fetch@1.1.1
	@protobufjs/float@1.0.2
	@protobufjs/path@1.1.2
	@protobufjs/pool@1.1.0
	@protobufjs/utf8@1.1.1
	@rolldown/binding-linux-arm64-gnu@1.2.14|arm64
	@rolldown/binding-linux-arm64-gnu@1.2.19|arm64
	@rolldown/binding-linux-arm64-musl@1.2.14|arm64,elibc_musl
	@rolldown/binding-linux-arm64-musl@1.2.19|arm64,elibc_musl
	@rolldown/binding-linux-x64-gnu@1.2.14|amd64
	@rolldown/binding-linux-x64-gnu@1.2.19|amd64
	@rolldown/binding-linux-x64-musl@1.2.14|amd64,elibc_musl
	@rolldown/binding-linux-x64-musl@1.2.19|amd64,elibc_musl
	@rolldown/pluginutils@1.0.1
	@shikijs/core@4.4.3
	@shikijs/engine-javascript@4.4.3
	@shikijs/engine-oniguruma@4.4.3
	@shikijs/langs@4.4.3
	@shikijs/primitive@4.4.3
	@shikijs/themes@4.4.3
	@shikijs/types@4.4.3
	@shikijs/vscode-textmate@10.1.0
	@silvia-odwyer/photon@0.3.3
	@silvia-odwyer/photon-node@0.3.4
	@sindresorhus/is@7.2.0
	@smithy/core@3.33.3
	@smithy/credential-provider-imds@4.5.2
	@smithy/fetch-http-handler@5.8.0
	@smithy/node-http-handler@4.12.1
	@smithy/signature-v4@5.7.3
	@smithy/types@4.18.0
	@speed-highlight/core@1.2.24
	@stablelib/base64@1.0.1
	@standard-schema/spec@1.1.0
	@testing-library/dom@10.4.2
	@tybys/wasm-util@0.10.5
	@types/aria-query@5.0.4
	@types/chai@5.2.3
	@types/cross-spawn@6.0.6
	@types/deep-eql@4.0.2
	@types/estree@1.0.9
	@types/hast@3.0.5
	@types/hosted-git-info@3.0.5
	@types/jsdom@30.0.0
	@types/mdast@4.0.4
	@types/ms@2.1.0
	@types/node@22.19.19
	@types/proper-lockfile@4.1.4
	@types/react@19.2.14
	@types/react-dom@19.2.3
	@types/retry@0.12.0
	@types/retry@0.12.5
	@types/semver@7.7.1
	@types/tough-cookie@4.0.5
	@types/unist@3.0.3
	@types/ws@8.18.2
	@types/ws@8.5.10
	@typescript/typescript-linux-arm64@7.1.1-rc|arm64
	@typescript/typescript-linux-x64@7.1.1-rc|amd64
	@ungap/structured-clone@1.4.0
	@vitest-evals/core@0.15.0
	@vitest-evals/report-ui@0.15.0
	@vitest/expect@4.1.12
	@vitest/mocker@4.1.12
	@vitest/pretty-format@4.1.12
	@vitest/runner@4.1.12
	@vitest/snapshot@4.1.12
	@vitest/spy@4.1.12
	@vitest/utils@4.1.12
	@xterm/headless@5.5.0
	agent-base@7.1.4
	agent-base@9.0.0
	ajv@8.20.0
	ajv-formats@3.0.1
	ansi-regex@5.0.1
	ansi-styles@5.2.0
	aria-query@5.3.0
	articulated@1.4.0
	asn1@0.2.6
	assertion-error@2.0.1
	ata-validator@1.61.3
	balanced-match@4.0.4
	base64-js@1.5.1
	bcp-47@2.1.2
	bcp-47-match@2.0.3
	bcrypt-pbkdf@1.0.2
	bignumber.js@9.3.1
	bl@4.1.0
	bowser@2.14.1
	brace-expansion@5.0.12
	buffer@5.7.1
	buffer-equal-constant-time@1.0.1
	buildcheck@0.0.7
	canvas@3.2.3
	cbor2@2.3.0
	ccount@2.0.1
	chai@6.3.0
	chalk@6.0.0
	character-entities@2.0.2
	character-entities-html4@2.1.0
	character-entities-legacy@3.0.0
	chownr@1.1.4
	cjs-module-lexer@1.2.3
	comma-separated-tokens@2.0.3
	commander@15.1.0
	convert-source-map@2.0.0
	cookie@1.1.1
	cpu-features@0.0.10
	crelt@1.0.7
	cross-spawn@7.1.2
	csstype@3.2.3
	data-uri-to-buffer@4.0.1
	data-urls@8.0.0
	debug@4.4.3
	decimal.js@10.6.0
	decompress-response@6.0.0
	deep-extend@0.6.0
	dequal@2.0.3
	detect-libc@2.1.2
	devlop@1.1.0
	diff@8.0.4
	dom-accessibility-api@0.5.16
	ecdsa-sig-formatter@1.0.11
	end-of-stream@1.4.5
	entities@9.0.0
	error-stack-parser-es@1.0.5
	es-module-lexer@2.3.1
	esbuild@0.28.2
	estree-walker@3.0.3
	expand-template@2.0.3
	expect-type@1.3.0
	extend@3.0.2
	fake-indexeddb@6.2.6
	fast-deep-equal@3.1.3
	fast-sha256@1.3.0
	fast-uri@3.1.9
	fdir@6.5.0
	fetch-blob@3.2.0
	formdata-polyfill@4.0.10
	fs-constants@1.0.0
	gaxios@7.1.4
	gcp-metadata@8.1.2
	get-east-asian-width@1.6.0
	github-from-package@0.0.0
	google-auth-library@10.6.2
	google-logging-utils@1.1.3
	graceful-fs@4.2.11
	hast-util-to-html@9.0.7
	hast-util-whitespace@3.0.0
	highlight.js@10.7.3
	hosted-git-info@9.0.3
	html-encoding-sniffer@7.0.0
	html-void-elements@3.0.0
	http-proxy-agent@9.1.0
	https-proxy-agent@7.0.6
	https-proxy-agent@9.1.0
	ieee754@1.2.1
	ignore@7.0.8
	inherits@2.0.4
	ini@1.3.8
	is-alphabetical@2.0.1
	is-alphanumerical@2.0.1
	is-decimal@2.0.1
	is-potential-custom-element-name@1.0.1
	isexe@2.0.0
	jiti@2.7.0
	js-tokens@4.0.0
	jsdom@31.0.1
	json-bigint@1.0.0
	json-schema-to-ts@3.1.1
	json-schema-traverse@1.0.0
	jwa@2.0.1
	jws@4.0.1
	katex@0.19.1
	kleur@4.1.5
	lightningcss@1.33.0
	lightningcss-linux-arm64-gnu@1.33.0|arm64
	lightningcss-linux-arm64-musl@1.33.0|arm64,elibc_musl
	lightningcss-linux-x64-gnu@1.33.0|amd64
	lightningcss-linux-x64-musl@1.33.0|amd64,elibc_musl
	long@5.3.2
	lovely-mermaid@0.3.3
	lru-cache@11.6.0
	lz-string@1.5.0
	magic-string@0.30.21
	marked@18.0.11
	marked@18.3.0
	marked-cjk-friendly@0.1.2
	marked-cjk-friendly@0.1.3
	mdast-util-to-hast@13.2.2
	micromark-util-character@2.1.1
	micromark-util-encode@2.0.1
	micromark-util-sanitize-uri@2.0.1
	micromark-util-symbol@2.0.1
	micromark-util-types@2.0.3
	mimic-response@3.1.0
	miniflare@5.20261208.1
	minimatch@11.0.13
	minimist@1.2.8
	mkdirp-classic@0.5.3
	ms@2.1.3
	nan@2.27.0
	nanoid@3.3.20
	napi-build-utils@2.0.0
	node-abi@3.92.0
	node-addon-api@7.1.1
	node-domexception@1.0.0
	node-fetch@3.3.2
	obug@2.1.3
	once@1.4.0
	oniguruma-parser@0.12.2
	oniguruma-to-es@4.3.6
	openai@7.59.0
	p-retry@4.6.2
	parse5@8.1.1
	parse5-parser-stream@8.1.1
	partial-json@0.1.7
	path-key@3.1.1
	pathe@2.0.3
	pele@1.13.0
	picocolors@1.1.1
	picomatch@4.0.7
	pnpm@11.15.1
	postcss@8.5.35
	prebuild-install@7.1.3
	pretty-format@27.5.1
	proper-lockfile@4.1.2
	property-information@7.2.0
	protobufjs@7.6.6
	proxy-agent-negotiate@1.1.0
	pump@3.0.4
	punycode@2.3.1
	quickjs-wasi@3.6.2
	rc@1.2.8
	react@19.3.0
	react-dom@19.3.0
	react-is@17.0.2
	readable-stream@3.6.2
	regex@6.1.0
	regex-recursion@6.0.2
	regex-utilities@2.3.0
	require-from-string@2.0.2
	reselect@5.3.0
	retry@0.12.0
	retry@0.13.1
	rolldown@1.2.14
	rolldown@1.2.19
	safe-buffer@5.2.1
	safer-buffer@2.1.2
	saxes@6.0.0
	scheduler@0.28.0
	semver@7.8.6
	sharp@0.35.5
	shebang-command@2.0.0
	shebang-regex@3.0.0
	shiki@4.4.3
	siginfo@2.0.0
	signal-exit@3.0.7
	simple-concat@1.0.1
	simple-get@4.0.1
	source-map-js@1.3.0
	space-separated-tokens@2.0.2
	sparse-array-rled@2.0.1
	ssh2@1.17.0
	stackback@0.0.2
	standardwebhooks@1.1.1
	std-env@4.2.0
	string_decoder@1.3.0
	stringify-entities@4.0.5
	strip-json-comments@2.0.1
	style-mod@4.1.5
	supports-color@10.2.2
	tar-fs@2.1.4
	tar-stream@2.2.0
	tinybench@2.9.0
	tinyexec@1.2.4
	tinyglobby@0.2.17
	tinyrainbow@3.1.0
	tldts@7.6.6
	tldts-core@7.6.6
	tough-cookie@6.1.0
	tr46@7.0.0
	trim-lines@3.0.1
	ts-algebra@2.0.0
	tslib@2.8.1
	tunnel-agent@0.6.0
	tweetnacl@0.14.5
	typebox@1.1.38
	typebox@1.3.27
	typescript@7.1.1-rc
	undici@6.29.1
	undici@8.12.4
	undici@8.13.1
	undici-types@6.21.0
	undici-types@8.14.1
	unist-util-is@6.0.1
	unist-util-position@5.0.0
	unist-util-stringify-position@4.0.0
	unist-util-visit@5.2.0
	unist-util-visit-parents@6.1.0
	use-sync-external-store@1.7.0
	util-deprecate@1.0.2
	vfile@6.0.3
	vfile-message@4.0.4
	vite@8.3.7
	vitest@4.1.12
	vitest-evals@0.15.0
	w3c-keyname@2.2.8
	w3c-xmlserializer@6.0.0
	web-streams-polyfill@3.3.3
	webidl-conversions@8.0.1
	whatwg-mimetype@5.0.0
	whatwg-url@17.3.1
	which@2.0.2
	why-is-node-running@2.3.0
	workerd@1.20261208.1
	wrappy@1.0.2
	ws@8.23.1
	ws@8.23.2
	xml-name-validator@5.0.0
	xmlchars@2.2.0
	yaml@2.9.0
	youch@4.1.0-beta.10
	youch-core@0.3.3
	zod@4.6.6
	zod@4.6.7
	zwitch@2.0.4
"
NPM_STUB_PKGS="
	@ata-validator/native-darwin-arm64@1.61.3
	@ata-validator/native-darwin-x64@1.61.3
	@ata-validator/native-win32-x64@1.61.3
	@biomejs/cli-darwin-arm64@2.3.5
	@biomejs/cli-darwin-x64@2.3.5
	@biomejs/cli-win32-arm64@2.3.5
	@biomejs/cli-win32-x64@2.3.5
	@cloudflare/workerd-darwin-64@1.20261208.1
	@cloudflare/workerd-darwin-arm64@1.20261208.1
	@cloudflare/workerd-windows-64@1.20261208.1
	@earendil-works/gondolin-krun-runner-darwin-arm64@0.14.0
	@esbuild/aix-ppc64@0.28.2
	@esbuild/android-arm64@0.28.2
	@esbuild/android-arm@0.28.2
	@esbuild/android-x64@0.28.2
	@esbuild/darwin-arm64@0.28.2
	@esbuild/darwin-x64@0.28.2
	@esbuild/freebsd-arm64@0.28.2
	@esbuild/freebsd-x64@0.28.2
	@esbuild/linux-arm@0.28.2
	@esbuild/linux-ia32@0.28.2
	@esbuild/linux-loong64@0.28.2
	@esbuild/linux-mips64el@0.28.2
	@esbuild/linux-ppc64@0.28.2
	@esbuild/linux-riscv64@0.28.2
	@esbuild/linux-s390x@0.28.2
	@esbuild/netbsd-arm64@0.28.2
	@esbuild/netbsd-x64@0.28.2
	@esbuild/openbsd-arm64@0.28.2
	@esbuild/openbsd-x64@0.28.2
	@esbuild/openharmony-arm64@0.28.2
	@esbuild/sunos-x64@0.28.2
	@esbuild/win32-arm64@0.28.2
	@esbuild/win32-ia32@0.28.2
	@esbuild/win32-x64@0.28.2
	@img/sharp-darwin-arm64@0.35.5
	@img/sharp-darwin-x64@0.35.5
	@img/sharp-freebsd-wasm32@0.35.5
	@img/sharp-libvips-darwin-arm64@1.3.4
	@img/sharp-libvips-darwin-x64@1.3.4
	@img/sharp-libvips-linux-arm@1.3.4
	@img/sharp-libvips-linux-ppc64@1.3.4
	@img/sharp-libvips-linux-riscv64@1.3.4
	@img/sharp-libvips-linux-s390x@1.3.4
	@img/sharp-linux-arm@0.35.5
	@img/sharp-linux-ppc64@0.35.5
	@img/sharp-linux-riscv64@0.35.5
	@img/sharp-linux-s390x@0.35.5
	@img/sharp-webcontainers-wasm32@0.35.5
	@img/sharp-win32-arm64@0.35.5
	@img/sharp-win32-ia32@0.35.5
	@img/sharp-win32-x64@0.35.5
	@rolldown/binding-android-arm-eabi@1.2.14
	@rolldown/binding-android-arm-eabi@1.2.19
	@rolldown/binding-android-arm64@1.2.14
	@rolldown/binding-android-arm64@1.2.19
	@rolldown/binding-darwin-arm64@1.2.14
	@rolldown/binding-darwin-arm64@1.2.19
	@rolldown/binding-darwin-x64@1.2.14
	@rolldown/binding-darwin-x64@1.2.19
	@rolldown/binding-freebsd-x64@1.2.14
	@rolldown/binding-freebsd-x64@1.2.19
	@rolldown/binding-linux-arm-gnueabihf@1.2.14
	@rolldown/binding-linux-arm-gnueabihf@1.2.19
	@rolldown/binding-linux-ppc64-gnu@1.2.14
	@rolldown/binding-linux-ppc64-gnu@1.2.19
	@rolldown/binding-linux-s390x-gnu@1.2.14
	@rolldown/binding-linux-s390x-gnu@1.2.19
	@rolldown/binding-openharmony-arm64@1.2.14
	@rolldown/binding-openharmony-arm64@1.2.19
	@rolldown/binding-wasm32-wasi@1.2.19
	@rolldown/binding-win32-arm64-msvc@1.2.14
	@rolldown/binding-win32-arm64-msvc@1.2.19
	@rolldown/binding-win32-x64-msvc@1.2.14
	@rolldown/binding-win32-x64-msvc@1.2.19
	@typescript/typescript-aix-ppc64@7.1.1-rc
	@typescript/typescript-android-arm64@7.1.1-rc
	@typescript/typescript-darwin-arm64@7.1.1-rc
	@typescript/typescript-darwin-x64@7.1.1-rc
	@typescript/typescript-freebsd-arm64@7.1.1-rc
	@typescript/typescript-freebsd-x64@7.1.1-rc
	@typescript/typescript-linux-arm@7.1.1-rc
	@typescript/typescript-linux-loong64@7.1.1-rc
	@typescript/typescript-linux-mips64el@7.1.1-rc
	@typescript/typescript-linux-ppc64@7.1.1-rc
	@typescript/typescript-linux-riscv64@7.1.1-rc
	@typescript/typescript-linux-s390x@7.1.1-rc
	@typescript/typescript-netbsd-arm64@7.1.1-rc
	@typescript/typescript-netbsd-x64@7.1.1-rc
	@typescript/typescript-openbsd-arm64@7.1.1-rc
	@typescript/typescript-openbsd-x64@7.1.1-rc
	@typescript/typescript-sunos-x64@7.1.1-rc
	@typescript/typescript-win32-arm64@7.1.1-rc
	@typescript/typescript-win32-x64@7.1.1-rc
	fsevents@2.3.3
	lightningcss-android-arm64@1.33.0
	lightningcss-darwin-arm64@1.33.0
	lightningcss-darwin-x64@1.33.0
	lightningcss-freebsd-x64@1.33.0
	lightningcss-linux-arm-gnueabihf@1.33.0
	lightningcss-win32-arm64-msvc@1.33.0
	lightningcss-win32-x64-msvc@1.33.0
"

inherit edo npm optfeature

DESCRIPTION="AI agent toolkit and interactive coding agent CLI"
HOMEPAGE="https://pi.dev https://github.com/earendil-works/pi"
SRC_URI="
	https://github.com/earendil-works/pi/archive/refs/tags/v${PV}.tar.gz -> ${P}.gh.tar.gz
	https://registry.npmjs.org/@earendil-works/pi-ai/-/pi-ai-${PV}.tgz -> ${P}-model-data.tgz
	${NPM_PKG_URIS}
"

LICENSE="MIT"
# Dependent npm package licenses
LICENSE+="
	0BSD Apache-2.0 BlueOak-1.0.0 BSD BSD-2 ISC MIT MPL-2.0 Unlicense
	|| ( MIT WTFPL-2 ) || ( BSD GPL-2 )
"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
RESTRICT="mirror"

# pi's bundled esbuild API refuses a binary of any other version
ESBUILD_SLOT="0.28.2"

RDEPEND="
	>=net-libs/nodejs-22.19.0
	dev-util/esbuild:${ESBUILD_SLOT}
	dev-vcs/git
	sys-apps/fd
	sys-apps/ripgrep
"
BDEPEND="
	${NPM_NODE_DEPEND}
	dev-util/esbuild:${ESBUILD_SLOT}
"

# Workspace packages published alongside the CLI
PI_WORKSPACES=( chord tui telemetry codemode mcp ai agent coding-agent schema )

src_prepare() {
	default

	# The model catalogue is generated from provider APIs before publishing
	# and is not in git. Take it from the published pi-ai package.
	mkdir -p packages/ai/src/providers || die
	cp -r "${WORKDIR}"/package/dist/providers/data packages/ai/src/providers/ || die
}

src_configure() {
	export ESBUILD_BINARY_PATH="${BROOT}/usr/bin/esbuild-${ESBUILD_SLOT}"
	# canvas builds from source offline and misses <new> with current Node headers
	export CXXFLAGS="${CXXFLAGS} -include new"
	npm_with_registry npm ci
}

src_compile() {
	# build:offline uses the model data in the source tree instead of
	# fetching it
	edo npm run build:offline
	# The install lockfile ships generated in the release tarball; verify
	# it matches the root lockfile.
	edo node scripts/generate-coding-agent-install-lock.mjs --check

	local ws
	mkdir -p "${T}/packs" || die
	for ws in "${PI_WORKSPACES[@]}"; do
		edo npm pack --ignore-scripts --pack-destination "${T}/packs" \
			--workspace "packages/${ws}"
	done
}

src_install() {
	# Install the way upstream publishes it, resolving dependencies from
	# the offline registry. The install lockfile pins the exact tree;
	# esbuild comes from dev-util/esbuild instead of the npm package's
	# platform binaries, and clipboard access falls back to wl-paste or xclip.
	npm_registry_add "${T}"/packs/*.tgz
	mkdir -p "${T}/install" || die
	cp packages/coding-agent/install-lock/package.json \
		packages/coding-agent/install-lock/package-lock.json \
		"${T}/install/" || die
	npm_with_registry npm ci --prefix "${T}/install" \
		--omit=dev --omit=optional --install-links

	mkdir -p "${ED}/usr/lib" || die
	mv "${T}/install/node_modules" "${ED}/usr/lib/node_modules" || die

	newbin - pi <<-EOT
	#!/bin/sh
	export ESBUILD_BINARY_PATH="\${ESBUILD_BINARY_PATH:-${EPREFIX}/usr/bin/esbuild-${ESBUILD_SLOT}}"
	export PI_SKIP_VERSION_CHECK=1
	exec node "${EPREFIX}/usr/lib/node_modules/@earendil-works/pi-coding-agent/dist/bundle/cli.js" "\$@"
	EOT

	dodoc README.md
}

pkg_postinst() {
	optfeature_header "Optional clipboard image support:"
	optfeature "Wayland" gui-apps/wl-clipboard
	optfeature "X11" x11-misc/xclip
}
