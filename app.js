(function () {
  'use strict';

  /* ---------- Pure-JS FIPS 180-4 SHA-256 (works offline on file://) ---------- */
  var SHA_K = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
  ];

  function rotr(x, n) {
    return ((x >>> n) | (x << (32 - n))) >>> 0;
  }

  function utf8Bytes(str) {
    if (typeof TextEncoder !== 'undefined') {
      return new TextEncoder().encode(str);
    }
    var out = [];
    for (var i = 0; i < str.length; i++) {
      var c = str.charCodeAt(i);
      if (c < 0x80) {
        out.push(c);
      } else if (c < 0x800) {
        out.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
      } else if (c >= 0xd800 && c <= 0xdbff && i + 1 < str.length) {
        var next = str.charCodeAt(++i);
        var cp = ((c - 0xd800) << 10) + (next - 0xdc00) + 0x10000;
        out.push(
          0xf0 | (cp >> 18),
          0x80 | ((cp >> 12) & 0x3f),
          0x80 | ((cp >> 6) & 0x3f),
          0x80 | (cp & 0x3f)
        );
      } else {
        out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
      }
    }
    return new Uint8Array(out);
  }

  function sha256Hex(text) {
    var bytes = utf8Bytes(String(text));
    var bitLen = bytes.length * 8;
    var paddedLen = Math.ceil((bytes.length + 9) / 64) * 64;
    var padded = new Uint8Array(paddedLen);
    padded.set(bytes);
    padded[bytes.length] = 0x80;

    var view = new DataView(padded.buffer);
    view.setUint32(paddedLen - 8, Math.floor(bitLen / 0x100000000), false);
    view.setUint32(paddedLen - 4, bitLen >>> 0, false);

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    var w = new Uint32Array(64);

    for (var offset = 0; offset < paddedLen; offset += 64) {
      var i;
      for (i = 0; i < 16; i++) {
        w[i] = view.getUint32(offset + i * 4, false);
      }
      for (i = 16; i < 64; i++) {
        var s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        var s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) >>> 0;
      }

      var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;

      for (i = 0; i < 64; i++) {
        var S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        var ch = ((e & f) ^ (~e & g)) >>> 0;
        var temp1 = (h + S1 + ch + SHA_K[i] + w[i]) >>> 0;
        var S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        var maj = ((a & b) ^ (a & c) ^ (b & c)) >>> 0;
        var temp2 = (S0 + maj) >>> 0;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) >>> 0;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) >>> 0;
      }

      h0 = (h0 + a) >>> 0;
      h1 = (h1 + b) >>> 0;
      h2 = (h2 + c) >>> 0;
      h3 = (h3 + d) >>> 0;
      h4 = (h4 + e) >>> 0;
      h5 = (h5 + f) >>> 0;
      h6 = (h6 + g) >>> 0;
      h7 = (h7 + h) >>> 0;
    }

    var parts = [h0, h1, h2, h3, h4, h5, h6, h7];
    var hex = '';
    for (var j = 0; j < parts.length; j++) {
      hex += ('00000000' + parts[j].toString(16)).slice(-8);
    }
    return hex;
  }

  /* ---------- DOM Helper ---------- */
  function el(tag, attrs, children) {
    var node = document.createElement(tag);
    if (attrs) {
      Object.keys(attrs).forEach(function (k) {
        if (k === 'className') {
          node.className = attrs[k];
        } else if (k === 'text') {
          node.textContent = attrs[k];
        } else {
          node.setAttribute(k, attrs[k]);
        }
      });
    }
    if (children) {
      children.forEach(function (child) {
        if (child !== null && child !== undefined) {
          node.appendChild(typeof child === 'string' ? document.createTextNode(child) : child);
        }
      });
    }
    return node;
  }

  function copyText(text, btn, defaultLabel) {
    function markDone() {
      btn.textContent = '已复制';
      btn.classList.add('is-done');
      window.setTimeout(function () {
        btn.textContent = defaultLabel;
        btn.classList.remove('is-done');
      }, 1500);
    }

    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(markDone).catch(function () {
        fallbackCopy(text, markDone);
      });
    } else {
      fallbackCopy(text, markDone);
    }
  }

  function fallbackCopy(text, done) {
    var ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    ta.style.left = '-9999px';
    document.body.appendChild(ta);
    ta.select();
    try {
      document.execCommand('copy');
      done();
    } catch (err) {
      // Ignore copy failure in restricted context
    }
    document.body.removeChild(ta);
  }

  /* ---------- Shared Application State ---------- */
  var NODE_ORDER = ['trigger', 'current', 'history', 'pack', 'gate', 'model', 'truth', 'compare', 'claude'];

  var state = {
    route: 'enhanced',        // 'enhanced' | 'native'
    op: 'stop',               // 'stop' | 'link' | 'replay'
    selectedNode: 'pack',
    caseIndex: 0,
    demoMode: 'frozen',       // 'frozen' | 'reconstruct'
    payloadTab: 'enhanced',   // 'enhanced' | 'native' | 'both'
    nativePretty: false,
    revealedMap: {}
  };

  /* ---------- Dataflow Specification Engine (2 Routes x 3 Operations) ---------- */
  var COMBO_SUMMARY = {
    'enhanced:stop': {
      pill: 'Enhanced × Codex Stop',
      text: '先存本地建议。授权后，将最近对话和更早会话的相似样例合成一条消息。'
    },
    'enhanced:link': {
      pill: 'Enhanced × 粘贴链接',
      text: '选择一个已完成回合，用当时可见的样例生成提示词。预览后决定是否发送。'
    },
    'enhanced:replay': {
      pill: 'Enhanced × 冻结回放',
      text: '从快照复算候选排名，核对入选顺序与完整提示词，不访问新索引。'
    },
    'native:stop': {
      pill: 'Native × Codex Stop',
      text: '只读取当前会话。授权后，按原顺序发送可见消息，保留助手的公开进度。'
    },
    'native:link': {
      pill: 'Native × 粘贴链接',
      text: '选定一个已完成回合，按原始角色重建消息。预览后决定是否发送。'
    },
    'native:replay': {
      pill: 'Native × 冻结回放',
      text: '从快照校验消息内容、角色、顺序和预测指令，不检索其他会话。'
    }
  };

  function getNodeSpec(route, op, id) {
    var isEnh = route === 'enhanced';
    if (id === 'current' && op === 'replay') return {
      tag: '02A / SNAPSHOT', title: '复用已存对话',
      l1: isEnh ? '用户输入和最终回复' : '用户输入、进度和回复',
      l2: '不重读会话日志', status: '冻结窗口', tone: 'active',
      summary: '从记录中恢复当时保存的角色和文本，忽略后续回合。',
      cells: [['来源','本地 conversation'],['校验','检查内容与数据摘要'],['后续',isEnh?'重排快照中的候选':'核对原始消息顺序']]
    };

    if (id === 'trigger') {
      if (op === 'stop') {
        return {
          tag: '01 / ANCHOR T',
          title: '收到 Codex Stop',
          l1: '去重并保存本地建议',
          l2: '回合完成时刻记为 T',
          status: '当前通路起点',
          tone: 'active',
          summary: 'Stop 按 Agent、会话和回合去重。完成事件晚于 Stop 写入日志时，后台最多尝试读取五次。',
          cells: [
            ['截止时间', '当前结束回合的 task_complete 时点 T'],
            ['去重策略', '同回合事件去重，先落本地建议记录'],
            ['后续边界', '所有上下文截取与历史时间过滤均严格以 T 为界']
          ]
        };
      }
      if (op === 'link') {
        return {
          tag: '01 / ANCHOR T',
          title: '粘贴会话链接',
          l1: '选定任意已完成回合',
          l2: '以该轮结束时间为 T',
          status: '当前通路起点',
          tone: 'active',
          summary: '从本机会话中选一个已完成回合，再选择 Enhanced 或 Native。',
          cells: [
            ['截止时间', '用户手动选中的已完成回合 task_complete 时点 T'],
            ['模式选择', '单次选择 Enhanced 或 Native，方便同回合横向对照'],
            ['安全约束', '选定后只做本地预览构造，不会自动发送请求']
          ]
        };
      }
      return {
        tag: '01 / ANCHOR T',
        title: '加载冻结快照',
        l1: '锁定原 task_complete',
        l2: '按原时点 T 核对',
        status: '离线回放起点',
        tone: 'active',
        summary: '从本地快照恢复输入和截止时间 T，跳过实时索引。',
        cells: [
          ['截止时间', '冻结记录中保存的原 task_complete 时点 T'],
          ['隔离原则', '不扫描磁盘新会话，不重新抓取外部状态'],
          ['核对目标', '验证当时送往模型的真实输入是否保持完全一致']
        ]
      };
    }

    if (id === 'current') {
      if (isEnh) {
        return {
          tag: '02A / SESSION',
          title: '当前会话裁剪',
          l1: '截至 T 最近最多 8 轮',
          l2: 'user 与最终回复约 12k 字符',
          status: 'Enhanced 当前通道',
          tone: 'active',
          summary: '从选定回合向前取连续对话，遇到中断就停止。',
          cells: [
            ['保留范围', '连续最近最多 8 轮，只取 user 与助手最终回复'],
            ['长度预算', '当前对话片段总计约 12,000 字符'],
            ['过滤内容', '省略过程进度、工具明细、推理文本与私有指令']
          ]
        };
      }
      return {
        tag: '02A / SESSION',
        title: '当前会话时间线',
        l1: '用户输入、公开进度、回复',
        l2: '每条 12k，窗口 64k 字符',
        status: 'Native 唯一通道',
        tone: 'active',
        summary: '保留助手的公开进度和最终回复。超出窗口时，优先移除最早的回合。',
        cells: [
          ['保留范围', '按事件顺序保留可见 user、公开进度消息与最终回复'],
          ['长度预算', '单条消息约 12,000 字符，整窗上限 64,000 字符'],
          ['过滤内容', '仍不含 Codex 私有指令、响应缓存、工具与推理内容']
        ]
      };
    }

    if (id === 'history') {
      if (!isEnh) {
        return {
          tag: '02B / BYPASSED',
          title: '跳过跨会话索引',
          l1: '不读取其他会话记录',
          l2: '无需候选池或重排',
          status: 'Native 模式已跳过',
          tone: 'skipped',
          summary: '切换到 Native 路线后，跨会话检索分支完整断开。系统不访问其他会话，不计算 TF-IDF，也不在冻结记录中保存候选池。',
          cells: [
            ['路径状态', '直接旁路跳过，数据仅沿 02A 当前会话通道前进'],
            ['索引依赖', '零跨会话索引依赖，仅依据当前会话事件序列'],
            ['冻结差异', '冻结回放无需候选池，直接校验有序消息数组']
          ]
        };
      }
      if (op === 'replay') {
        return {
          tag: '02B / FROZEN POOL',
          title: '冻结候选池重排',
          l1: '读取快照完整合格池',
          l2: '核对样例顺序与提示词',
          status: '离线复核候选池',
          tone: 'active',
          summary: '用原候选池重新排序。即使没有入选的样例，也会影响词频。',
          cells: [
            ['数据来源', '冻结快照内保存的完整合格候选池，绝不读新索引'],
            ['复核动作', '核对 TF-IDF 与四维重排结果及最多 5 例入选顺序'],
            ['为何冻结', '避免后续新增会话改变词频与排序，确保历史输入可复现']
          ]
        };
      }
      return {
        tag: '02B / MEMORY',
        title: '跨会话历史重排',
        l1: '先筛选 T 前的合格样例',
        l2: 'TF-IDF 与重排，最多 5 例',
        status: 'Enhanced 跨会话通道',
        tone: 'active',
        summary: '用其他会话的请求、回复和当时的下一句作参考。先按时间过滤，避免未来的对话影响词频。',
        cells: [
          ['时间限制', '其他会话中含真实下一句的那一轮也必须在 T 之前完成'],
          ['筛选重排', '先过滤再算 TF-IDF，再按主题、阶段、意图、项目四维重排'],
          ['入选配额', '最多取 5 个不同会话各 1 例，冻结时完整保存合格池']
        ]
      };
    }

    if (id === 'pack') {
      if (isEnh) {
        return {
          tag: '03 / PAYLOAD',
          title: '单条提示词封装',
          l1: '合并对话、样例与指令',
          l2: '单个 user 文本与 SHA-256',
          status: '单文本封装',
          tone: 'active',
          summary: '把当前对话放入 conversation，把其他会话的样例放入 past_examples，再一起嵌入预测提示词。',
          cells: [
            ['消息结构', '单条 user 文本，内含当前对话、入选历史与预测指令'],
            ['核对摘要', '直接对最终完整提示词原文计算 SHA-256'],
            ['排除内容', '不含私有指令、响应缓存、工具明细、推理文本或目标下一句']
          ]
        };
      }
      return {
        tag: '03 / PAYLOAD',
        title: '多角色消息封装',
        l1: '末尾追加一条 user 指令',
        l2: '消息数组与 SHA-256 摘要',
        status: '多角色数组封装',
        tone: 'active',
        summary: '每条消息保留 role 和 content。应用在末尾追加预测指令，一次请求发送整个数组。',
        cells: [
          ['消息结构', '有序多条角色消息数组，末尾追加一条 user 预测指令'],
          ['核对摘要', '对完整消息数组的紧凑原文计算 SHA-256'],
          ['排除内容', '不含私有指令、响应缓存、工具明细、推理文本或目标下一句']
        ]
      };
    }

    if (id === 'gate') {
      if (op === 'stop') {
        return {
          tag: '04 / GATE',
          title: '保存快照与复查授权',
          l1: '保留原文和摘要',
          l2: '自动联网默认关闭',
          status: '发送前检查',
          tone: 'active',
          summary: 'Stop 先存本地建议。自动预测仅处理授权后的新回合，发送前和结果写回前都会复查授权。',
          cells: [
            ['默认行为', '仅写本地记录，自动联网开关默认处于关闭状态'],
            ['放行条件', '需明确授权，且仅针对新产生的回合触发联网'],
            ['复用能力', '已保存输入后续可在不同模型间手动复用，不自动跑']
          ]
        };
      }
      if (op === 'link') {
        return {
          tag: '04 / PREVIEW',
          title: '预览与确认发送',
          l1: '展示完整构造输入',
          l2: '确认后再发所选模型',
          status: '手动确认',
          tone: 'active',
          summary: '先在本地查看完整提示词或消息数组，选好模型并确认后发送。',
          cells: [
            ['预览机制', '发送前完整查看实际输入原文与结构'],
            ['触发方式', '必须人工确认并手动选择模型，绝不自动执行'],
            ['跨模型复用', '同一份已保存输入可直接切换模型再次手动验证']
          ]
        };
      }
      return {
        tag: '04 / VERIFY',
        title: '本地摘要校验',
        l1: '重算 SHA-256 核对',
        l2: '不联网，不读新索引',
        status: '离线核对终点',
        tone: 'active',
        summary: '重新构造输入，计算 SHA-256，与快照中的摘要比对。',
        cells: [
          ['核对内容', isEnh ? '核对合格候选池重排顺序、单文本提示词与 SHA-256' : '核对有序角色消息数组顺序、内容与 SHA-256'],
          ['网络策略', '只在本机执行'],
          ['数据流向', '输出通过与失败的数量']
        ]
      };
    }

    if (id === 'model') {
      if (op === 'stop') {
        return {
          tag: '05 / MODEL',
          title: '异步模型预测',
          l1: '仅处理授权后的新回合',
          l2: 'DeepSeek Flash high',
          status: '授权后异步执行',
          tone: 'active',
          summary: '后台请求返回一条建议或空值。请求失败时保留本地建议。',
          cells: [
            ['调用接口', 'DeepSeek Responses 接口，模型 deepseek-flash，档位 high'],
            ['触发边界', '仅限授权后的新回合异步执行，不回溯批量重跑旧回合'],
            ['结果去向', '预测候选落盘本地，仅在下方对照区与真实下一句比对']
          ]
        };
      }
      if (op === 'link') {
        return {
          tag: '05 / MODEL',
          title: '调用所选模型',
          l1: '可跨模型复用输入',
          l2: '每次发送前确认',
          status: '确认后执行',
          tone: 'active',
          summary: '确认后发送。可以手动复用同一份输入，对照不同模型的预测。',
          cells: [
            ['模型选择', '由用户逐次手动指定目标模型'],
            ['输入形态', isEnh ? '发送单个 user 文本' : '发送多条 role 消息数组'],
            ['结果去向', '预测候选送往下方对照区，与隔离的真实下一句并排审阅']
          ]
        };
      }
      return {
        tag: '05 / BLOCKED',
        title: '离线不预测',
        l1: '当前回放不调模型',
        l2: '复用输入须手动触发',
        status: '跳过模型调用',
        tone: 'skipped',
        summary: '回放只验证输入。要比较模型输出，需另行手动发起预测。',
        cells: [
          ['请求状态', '不请求模型，不消耗 API 额度'],
          ['复现价值', '先排除输入变化，再比较模型输出'],
          ['复用前提', '两模式保存的输入均可跨模型复用，但绝不自动执行']
        ]
      };
    }

    if (id === 'truth') {
      if (op === 'replay') return {
        tag: 'REF / SNAPSHOT', title: '原始输入快照',
        l1: isEnh ? '原始样例顺序与完整提示词' : '原始角色消息与预测指令',
        l2: '无需知道用户的下一句', status: '离线基准', tone: 'amber',
        summary: '离线回放核对输入是否一致，不评判建议是否命中。',
        cells: [['来源', '本机记录的 snapshot'], ['校验对象', '输入原文与 inputHash'], ['排除', '真实下一句与当前索引']]
      };
      var modeDetail = op === 'stop'
        ? 'Codex Stop 仅在后续检测到严格相邻回合时本地回填，非相邻回合不强行关联。'
        : (op === 'link'
          ? '点开核对时，从原会话读取相邻的下一轮。'
          : '冻结回放模式下仅读取当时关联记录，用于离线对照，不触碰模型通道。');
      return {
        tag: 'GT / ISOLATED',
        title: '用户实际输入的下一句',
        l1: '不放入本轮的模型输入',
        l2: op === 'stop' ? '检查回合相邻后，在本地回填' : (op === 'link' ? '按需从原会话读取下一轮' : '与冻结输入严格分轨 仅作离线对照'),
        status: '仅本地可见',
        tone: 'amber',
        summary: '本轮预测只读取 T 之前的内容。实际下一句出现后，可在本机判断预测是否符合意图。',
        cells: [
          ['泄漏防护', '实际下一句只参与本地核对，不写入模型请求'],
          ['当前模式规则', modeDetail],
          ['使用目的', '仅在本地与预测候选并排对照，评估输入构造质量']
        ]
      };
    }

    if (id === 'compare') {
      if (op === 'replay') return {
        tag: 'CMP / VERIFY', title: '离线校验结果',
        l1: isEnh ? '核对样例顺序和提示词原文' : '核对消息顺序、内容与指令',
        l2: '校验通过或失败，不调用模型', status: '纯本地', tone: 'active',
        summary: '使用 tool/verify_replay.dart 检查保存在本机的快照。',
        cells: [['对照对象', '重建的输入与原始快照'], ['报告', '仅输出通过数和失败数'], ['边界', '不重新生成建议，不评估命中率']]
      };
    }
    if (id === 'compare') return {
      tag: 'CMP / VERIFY', title: '本地核对',
      l1: '比较预测和实际输入的意图', l2: '可以复用同一份输入对比模型',
      status: '仅本地对照', tone: 'active',
      summary: '先比较动作、对象和关键限制，再判断预测是否命中。Turncast 不会自动提交建议。',
      cells: [['记录', op === 'stop' ? '最多保存 300 条 Stop 记录' : '最多保存 30 条链接记录'],
        ['模型对比','另选模型，手动确认后复用已保存的输入'],
        ['输入一致性',isEnh ? '比较完整提示词的 SHA-256' : '比较有序消息数组的 SHA-256']]
    };

    return {
      tag: 'ALT / CLAUDE CODE',
      title: 'Claude Code Stop',
      l1: '运行独立本地路径',
      l2: '不读取 Codex 跨会话索引',
      status: '独立本地旁路',
      tone: 'neutral',
      summary: 'Claude Code 的 Stop 事件独立处理，不进入上方的 Codex 预测流程。',
      cells: [
        ['路径隔离', '独立本地处理链路，不混入 Codex 会话索引'],
        ['索引边界', '不读取也不写入 Codex 跨会话候选池'],
        ['数据范围', '仅使用 Claude Code 事件中的内容']
      ]
    };
  }

  /* ---------- Render Desktop SVG & Mobile Pipeline ---------- */
  function setWire(id, cls, marker) {
    var elWire = document.getElementById(id);
    if (!elWire) return;
    elWire.setAttribute('class', 'svg-wire ' + cls);
    if (marker) {
      elWire.setAttribute('marker-end', 'url(#' + marker + ')');
    }
  }

  function setPulse(id, running, amber) {
    var elPulse = document.getElementById(id);
    if (!elPulse) return;
    if (!running) {
      elPulse.setAttribute('class', 'svg-pulse');
    } else {
      elPulse.setAttribute('class', amber ? 'svg-pulse is-amber-running' : 'svg-pulse is-running');
    }
  }

  function renderDesktopFlow() {
    var isEnh = state.route === 'enhanced';
    var op = state.op;
    var accentMarker = isEnh ? 'arr-green' : 'arr-native';

    // Update all node texts & visual states
    NODE_ORDER.forEach(function (id) {
      var spec = getNodeSpec(state.route, op, id);
      var g = document.querySelector('#flowSvg .svg-node[data-node="' + id + '"]');
      if (!g) return;

      var cls = 'svg-node';
      if (spec.tone === 'active') cls += ' is-active';
      else if (spec.tone === 'skipped') cls += ' is-skipped';
      else if (spec.tone === 'amber') cls += ' is-amber';
      else cls += ' is-neutral';

      if (id === 'model' && op === 'replay') cls += ' is-blocked-dot';
      if (state.selectedNode === id) cls += ' is-selected';
      g.setAttribute('class', cls);
      g.setAttribute('aria-label', spec.title + '，' + spec.l1 + '，' + spec.l2);
      g.setAttribute('aria-pressed', String(state.selectedNode === id));

      var tagEl = document.getElementById('svg-tag-' + id);
      var titleEl = document.getElementById('svg-title-' + id);
      var l1El = document.getElementById('svg-l1-' + id);
      var l2El = document.getElementById('svg-l2-' + id);

      if (tagEl) tagEl.textContent = spec.tag;
      if (titleEl) titleEl.textContent = spec.title;
      if (l1El) l1El.textContent = spec.l1;
      if (l2El) l2El.textContent = spec.l2;
    });

    // Update wires & optical pulses
    setWire('edge-t-c', 'is-active', accentMarker);
    setPulse('pulse-t-c', true, false);

    setWire('edge-c-p', 'is-active', accentMarker);
    setPulse('pulse-c-p', true, false);

    if (isEnh) {
      setWire('edge-t-h', 'is-active', accentMarker);
      setWire('edge-h-p', 'is-active', accentMarker);
      setPulse('pulse-t-h', true, false);
      setPulse('pulse-h-p', true, false);
    } else {
      setWire('edge-t-h', 'is-skipped', 'arr-mute');
      setWire('edge-h-p', 'is-skipped', 'arr-mute');
      setPulse('pulse-t-h', false, false);
      setPulse('pulse-h-p', false, false);
    }

    setWire('edge-p-g', 'is-active', accentMarker);
    setPulse('pulse-p-g', true, false);

    var histPillBg = document.getElementById('svg-hist-pill-bg');
    var histPillText = document.getElementById('svg-hist-pill-text');
    if (isEnh) {
      histPillBg.setAttribute('class', 'svg-badge-bg is-accent');
      histPillText.setAttribute('class', 'svg-badge-text is-accent');
      histPillText.textContent = op === 'replay' ? '冻结池复核' : '跨会话启用';
    } else {
      histPillBg.setAttribute('class', 'svg-badge-bg');
      histPillText.setAttribute('class', 'svg-badge-text');
      histPillText.textContent = 'Native 已跳过';
    }

    var gateBadgeBg = document.getElementById('svg-gate-badge-bg');
    var gateBadgeText = document.getElementById('svg-gate-badge-text');
    var dropBadgeText = document.getElementById('svg-drop-badge-text');

    var dropX = op === 'replay' ? 874 : 969;
    dropBadgeText.setAttribute('x', dropX);
    document.getElementById('svg-drop-badge-bg').setAttribute('x', dropX - 57);
    if (op === 'replay') {
      setWire('edge-g-m', 'is-blocked', 'arr-block');
      setPulse('pulse-g-m', false, false);
      setWire('edge-m-cmp', 'is-skipped', 'arr-mute');
      setPulse('pulse-m-cmp', false, false);
      setWire('edge-g-cmp', 'is-active', accentMarker);
      setPulse('pulse-g-cmp', true, false);

      gateBadgeBg.setAttribute('class', 'svg-badge-bg is-danger');
      gateBadgeText.setAttribute('class', 'svg-badge-text is-danger');
      gateBadgeText.textContent = '离线校验';
      dropBadgeText.textContent = '核对原始输入';
    } else if (op === 'stop') {
      setWire('edge-g-m', 'is-gated', accentMarker);
      setPulse('pulse-g-m', true, false);
      setWire('edge-m-cmp', 'is-active', accentMarker);
      setPulse('pulse-m-cmp', true, false);
      setWire('edge-g-cmp', 'is-skipped', 'arr-mute');
      setPulse('pulse-g-cmp', false, false);

      gateBadgeBg.setAttribute('class', 'svg-badge-bg is-accent');
      gateBadgeText.setAttribute('class', 'svg-badge-text is-accent');
      gateBadgeText.textContent = '授权后发送';
      dropBadgeText.textContent = '预测结果仅对照';
    } else {
      setWire('edge-g-m', 'is-active', accentMarker);
      setPulse('pulse-g-m', true, false);
      setWire('edge-m-cmp', 'is-active', accentMarker);
      setPulse('pulse-m-cmp', true, false);
      setWire('edge-g-cmp', 'is-skipped', 'arr-mute');
      setPulse('pulse-g-cmp', false, false);

      gateBadgeBg.setAttribute('class', 'svg-badge-bg is-accent');
      gateBadgeText.setAttribute('class', 'svg-badge-text is-accent');
      gateBadgeText.textContent = '确认后发送';
      dropBadgeText.textContent = '预测结果仅对照';
    }

    document.querySelector('.svg-pill-text').textContent = op === 'replay' ? '离线校验 · 使用原快照，无需真实下一句' : '目标下一句只供核对，不进入本次请求';
    setWire('edge-tr-cmp', 'is-amber', 'arr-amber');
    setPulse('pulse-tr-cmp', true, true);
  }

  function createMobileNodeBtn(id) {
    var spec = getNodeSpec(state.route, state.op, id);
    var cls = 'm-node';
    if (spec.tone === 'active') cls += ' is-active';
    else if (spec.tone === 'skipped') cls += ' is-skipped';
    else if (spec.tone === 'amber') cls += ' is-amber';
    if (state.selectedNode === id) cls += ' is-selected';

    var btn = el('button', {
      type: 'button',
      className: cls,
      'data-m-node': id
    }, [
      el('div', { className: 'm-node-top' }, [
        el('span', { className: 'm-node-code', text: spec.tag }),
        el('span', { className: 'm-node-status', text: spec.status })
      ]),
      el('div', { className: 'm-node-title', text: spec.title }),
      el('div', { className: 'm-node-desc', text: spec.l1 + '，' + spec.l2 })
    ]);

    btn.addEventListener('click', function () {
      state.selectedNode = id;
      renderFlowAll();
      document.querySelector('.flow-inspector').scrollIntoView({block:'nearest'});
    });
    return btn;
  }

  function createMobileConnector(label, variant) {
    var cls = 'm-connector' + (variant ? ' ' + variant : '');
    return el('div', { className: cls }, [
      el('span', { className: 'm-connector-tag', text: label })
    ]);
  }

  function renderMobileFlow() {
    var host = document.getElementById('mobilePipeline');
    if (!host) return;
    host.textContent = '';

    var isEnh = state.route === 'enhanced';
    var op = state.op;

    host.appendChild(createMobileNodeBtn('trigger'));
    host.appendChild(createMobileConnector(op === 'replay'
      ? (isEnh ? '读取已存对话和候选池' : '读取已存消息序列')
      : (isEnh ? '读取对话并检索历史' : '只读当前会话'), ''));

    var branch = el('div', { className: 'm-branch-grid' }, [
      createMobileNodeBtn('current'),
      createMobileNodeBtn('history')
    ]);
    host.appendChild(branch);

    host.appendChild(createMobileConnector(isEnh ? '合并单条 user 文本' : '封装多角色消息数组', ''));
    host.appendChild(createMobileNodeBtn('pack'));

    host.appendChild(createMobileConnector('不含私有指令 · 缓存 · 工具 · 推理', ''));
    host.appendChild(createMobileNodeBtn('gate'));

    if (op === 'replay') {
      host.appendChild(createMobileConnector('离线回放阻断联网，不预测', 'is-blocked'));
    } else if (op === 'stop') {
      host.appendChild(createMobileConnector('明确授权后仅新回合异步发送', ''));
    } else {
      host.appendChild(createMobileConnector('预览确认后发给所选模型', ''));
    }
    host.appendChild(createMobileNodeBtn('model'));

    host.appendChild(el('div', { className: 'm-barrier', text: op === 'replay' ? '用原快照核对输入' : '本轮答案只供核对' }));

    host.appendChild(createMobileNodeBtn('truth'));
    host.appendChild(createMobileConnector(op === 'replay' ? '与本地校验结果并排对照' : '与预测候选独立并排对照', 'is-amber'));
    host.appendChild(createMobileNodeBtn('compare'));

    var claudeWrap = el('div', { className: 'm-claude-note' }, [
      createMobileNodeBtn('claude')
    ]);
    host.appendChild(claudeWrap);
  }

  function renderInspector() {
    var spec = getNodeSpec(state.route, state.op, state.selectedNode);
    var stepEl = document.getElementById('inspectorStep');
    var titleEl = document.getElementById('inspectorTitle');
    var stateEl = document.getElementById('inspectorState');
    var sumEl = document.getElementById('inspectorSummary');
    var gridEl = document.getElementById('inspectorGrid');

    stepEl.textContent = spec.tag;
    stepEl.className = spec.tone === 'amber' ? 'inspector-step is-amber' : 'inspector-step';
    titleEl.textContent = spec.title;
    stateEl.textContent = spec.status;
    sumEl.textContent = spec.summary;

    gridEl.textContent = '';
    spec.cells.forEach(function (pair) {
      gridEl.appendChild(el('div', null, [
        el('div', { className: 'inspector-cell-k', text: pair[0] }),
        el('div', { className: 'inspector-cell-v', text: pair[1] })
      ]));
    });
  }

  function renderFlowAll() {
    document.body.setAttribute('data-route', state.route);

    var routeBtns = document.querySelectorAll('button[data-route]');
    routeBtns.forEach(function (btn) {
      btn.setAttribute('aria-pressed', btn.getAttribute('data-route') === state.route ? 'true' : 'false');
    });

    var opBtns = document.querySelectorAll('[data-op]');
    opBtns.forEach(function (btn) {
      btn.setAttribute('aria-pressed', btn.getAttribute('data-op') === state.op ? 'true' : 'false');
    });

    var demoRouteBtns = document.querySelectorAll('[data-demo-route]');
    demoRouteBtns.forEach(function (btn) {
      btn.setAttribute('aria-pressed', btn.getAttribute('data-demo-route') === state.route ? 'true' : 'false');
    });

    var combo = COMBO_SUMMARY[state.route + ':' + state.op];
    if (combo) {
      document.getElementById('flowSummaryPill').textContent = combo.pill;
      document.getElementById('flowSummaryText').textContent = combo.text;
    }

    renderDesktopFlow();
    renderMobileFlow();
    renderInspector();
  }

  /* ---------- Offline Interactive Demo (Driven by window.TURNCAST_CASES) ---------- */
  function getCases() {
    if (Array.isArray(window.TURNCAST_CASES) && window.TURNCAST_CASES.length > 0) {
      return window.TURNCAST_CASES;
    }
    return [];
  }

  function safeParseNativeMessages(rawJson) {
    try {
      var parsed = JSON.parse(rawJson);
      if (Array.isArray(parsed)) {
        return parsed;
      }
    } catch (e) {
      // Return null on malformed JSON
    }
    return null;
  }

  function buildCaseTabs(cases) {
    var host = document.getElementById('demoCaseTabs');
    host.textContent = '';
    cases.forEach(function (item, idx) {
      var btn = el('button', {
        type: 'button',
        className: 'seg-btn',
        role: 'tab',
        'aria-selected': idx === state.caseIndex ? 'true' : 'false',
        'aria-pressed': idx === state.caseIndex ? 'true' : 'false'
      }, [
        el('span', { text: (item.id ? item.id.toUpperCase() + ' · ' : '') + (item.name || ('案例 ' + (idx + 1))) })
      ]);
      btn.addEventListener('click', function () {
        state.caseIndex = idx;
        renderDemo();
      });
      host.appendChild(btn);
    });
  }

  function renderDemo() {
    var cases = getCases();
    var emptyEl = document.getElementById('demoEmptyNotice');
    var wsEl = document.getElementById('demoWorkspace');

    if (!cases.length) {
      emptyEl.classList.remove('hidden');
      wsEl.classList.add('hidden');
      return;
    }

    emptyEl.classList.add('hidden');
    wsEl.classList.remove('hidden');

    if (state.caseIndex >= cases.length) {
      state.caseIndex = 0;
    }
    var item = cases[state.caseIndex];
    var isEnh = state.route === 'enhanced';
    var isReconstruct = state.demoMode === 'reconstruct';

    buildCaseTabs(cases);

    // Sync mode buttons
    document.querySelectorAll('[data-demo-mode]').forEach(function (btn) {
      btn.setAttribute('aria-pressed', btn.getAttribute('data-demo-mode') === state.demoMode ? 'true' : 'false');
    });

    // Compute real SHA-256 on exact original inputs
    var inputKey = isReconstruct ? 'reducedInput' : 'input';
    var enhRaw = item.enhanced[inputKey];
    var natRaw = item.native[inputKey];
    var enhComputed = sha256Hex(enhRaw);
    var natComputed = sha256Hex(natRaw);

    var enhExpected = item.enhanced && item.enhanced.hash ? String(item.enhanced.hash) : '';
    var natExpected = item.native && item.native.hash ? String(item.native.hash) : '';
    var enhReduced = item.enhanced && item.enhanced.reducedHash ? String(item.enhanced.reducedHash) : '';
    var natReduced = item.native && item.native.reducedHash ? String(item.native.reducedHash) : '';

    var enhMatches = enhComputed === (isReconstruct ? enhReduced : enhExpected);
    var natMatches = natComputed === (isReconstruct ? natReduced : natExpected);

    // Update hash comparison strip
    var hashEnhCard = document.getElementById('hashEnhCard');
    var hashNatCard = document.getElementById('hashNatCard');
    hashEnhCard.classList.toggle('is-focused', isEnh);
    hashNatCard.classList.toggle('is-focused', !isEnh);

    var hashEnhBadge = document.getElementById('hashEnhBadge');
    var hashNatBadge = document.getElementById('hashNatBadge');
    var hashEnhVal = document.getElementById('hashEnhVal');
    var hashNatVal = document.getElementById('hashNatVal');
    var hashEnhSub = document.getElementById('hashEnhSub');
    var hashNatSub = document.getElementById('hashNatSub');

    hashEnhVal.textContent = isReconstruct ? '原摘要  ' + enhExpected : enhExpected;
    hashNatVal.textContent = isReconstruct ? '原摘要  ' + natExpected : natExpected;

    if (isReconstruct) {
      hashEnhBadge.textContent = enhMatches ? '移除末条样例' : '摘要不匹配';
      hashEnhBadge.className = 'hash-badge is-diff';
      hashEnhSub.textContent = '新摘要  ' + (enhReduced || '未提供');
      hashEnhSub.classList.remove('hidden');

      hashNatBadge.textContent = natMatches ? '移除公开进度' : '摘要不匹配';
      hashNatBadge.className = 'hash-badge is-diff';
      hashNatSub.textContent = '新摘要  ' + (natReduced || '未提供');
      hashNatSub.classList.remove('hidden');
    } else {
      hashEnhBadge.textContent = enhMatches ? '原文一致' : '摘要不匹配';
      hashEnhBadge.className = 'hash-badge';
      hashEnhSub.classList.add('hidden');

      hashNatBadge.textContent = natMatches ? '原文一致' : '摘要不匹配';
      hashNatBadge.className = 'hash-badge';
      hashNatSub.classList.add('hidden');
    }

    // Render Current Session Turns (strictly: progress only shown in Native)
    var turnsHost = document.getElementById('demoTurnsList');
    var turnsBadge = document.getElementById('demoTurnsBadge');
    turnsHost.textContent = '';

    var turns = Array.isArray(item.turns) ? item.turns : [];
    var visibleTurns = isEnh
      ? turns.filter(function (t) { return t.kind !== 'progress'; })
      : turns;

    var hiddenProgressCount = turns.length - visibleTurns.length;
    if (isEnh) {
      turnsBadge.textContent = 'Enhanced 保留 ' + visibleTurns.length + ' 条（已省略 ' + hiddenProgressCount + ' 条进度）';
    } else {
      turnsBadge.textContent = isReconstruct
        ? 'Native 模拟去掉公开进度，对照 reducedHash 变化'
        : 'Native 完整按序保留 ' + visibleTurns.length + ' 条（含公开进度）';
    }

    visibleTurns.forEach(function (turn) {
      var kind = turn.kind || 'agent';
      var isDroppedProgress = !isEnh && isReconstruct && kind === 'progress';
      var cls = 'turn-item';
      if (kind === 'user') cls += ' is-user';
      else if (kind === 'progress') cls += ' is-progress';
      if (isDroppedProgress) cls += ' is-dropped';

      var metaChildren = [
        el('span', { className: 'turn-role', text: turn.role || kind })
      ];
      if (isDroppedProgress) {
        metaChildren.push(el('span', { className: 'turn-flag', text: '模拟重构时省略' }));
      }

      turnsHost.appendChild(el('div', { className: cls }, [
        el('div', { className: 'turn-meta' }, metaChildren),
        el('p', { className: 'turn-text', text: turn.text || '' })
      ]));
    });

    // Render Route Evidence Panel (Enhanced: memories / Native: ordered roles from native.input)
    var evTitle = document.getElementById('demoEvidenceTitle');
    var evBadge = document.getElementById('demoEvidenceBadge');
    var evBody = document.getElementById('demoEvidenceBody');
    evBody.textContent = '';

    if (isEnh) {
      var memories = Array.isArray(item.memories) ? item.memories : [];
      evTitle.textContent = '跨会话样例';
      evBadge.textContent = isReconstruct
        ? '模拟移除末例，演示索引变化导致重排偏移'
        : '共 ' + memories.length + ' 个不同会话（均在 T 前完成）';

      memories.forEach(function (mem, idx) {
        var isLastDropped = isReconstruct && idx === memories.length - 1;
        var card = el('details', { className: 'memory-card' + (isLastDropped ? ' is-dropped' : '') });

        var top = el('summary', { className: 'memory-top' }, [
          el('span', { className: 'memory-session', text: mem.session || ('会话 ' + (idx + 1)) }),
          el('span', { className: 'memory-time', text: isLastDropped ? '本次移除' : (mem.time || '') })
        ]);
        if (idx === 0 && !isLastDropped) card.open = true;
        card.appendChild(top);

        if (mem.summary) {
          card.appendChild(el('p', { className: 'memory-summary', text: mem.summary }));
        }

        if (Array.isArray(mem.dims) && mem.dims.length) {
          var dimsRow = el('div', { className: 'dims-row' });
          mem.dims.forEach(function (d) {
            dimsRow.appendChild(el('span', { className: 'dim-tag', text: String(d) }));
          });
          card.appendChild(dimsRow);
        }

        var triple = el('div', { className: 'memory-triple' }, [
          el('div', { className: 'triple-row' }, [
            el('span', { className: 'triple-k', text: '当时请求' }),
            el('span', { className: 'triple-v', text: mem.req || '' })
          ]),
          el('div', { className: 'triple-row' }, [
            el('span', { className: 'triple-k', text: '当时回复' }),
            el('span', { className: 'triple-v', text: mem.reply || '' })
          ]),
          el('div', { className: 'triple-row is-next' }, [
            el('span', { className: 'triple-k', text: '历史下句' }),
            el('span', { className: 'triple-v', text: mem.nextReal || '' })
          ])
        ]);
        card.appendChild(triple);
        evBody.appendChild(card);
      });
    } else {
      evTitle.textContent = '消息顺序';
      var parsedMsgs = safeParseNativeMessages(natRaw);
      evBadge.textContent = parsedMsgs
        ? '共 ' + parsedMsgs.length + ' 条角色消息（含追加的预测指令）'
        : '无候选池，按序发送消息数组';

      if (parsedMsgs && parsedMsgs.length) {
        parsedMsgs.forEach(function (msg, idx) {
          var isTail = idx === parsedMsgs.length - 1;
          var row = el('div', { className: 'msg-row' + (isTail ? ' is-tail' : '') }, [
            el('div', { className: 'msg-head' }, [
              el('span', { text: '#' + (idx + 1) + '  ' + (msg.role || 'unknown') }),
              el('span', { text: isTail ? '追加的预测指令' : '会话消息' })
            ]),
            el('p', { className: 'msg-content', text: isTail ? '只预测下一条用户消息，返回单行建议或空值。完整指令见消息数组。' : msg.content })
          ]);
          evBody.appendChild(row);
        });
      } else {
        evBody.appendChild(el('div', { className: 'msg-row', text: 'Native 模式不读取跨会话历史索引，也不依赖候选池。' }));
      }
    }

    // Render Payload Tabs & Content
    document.querySelectorAll('[data-payload-tab]').forEach(function (btn) {
      btn.setAttribute('aria-selected', btn.getAttribute('data-payload-tab') === state.payloadTab ? 'true' : 'false');
    });

    var nativeFmtBtn = document.getElementById('demoNativeFmtBtn');
    var payloadBody = document.getElementById('demoPayloadBody');
    var payloadNote = document.getElementById('demoPayloadNote');
    payloadBody.textContent = '';

    var showFmtToggle = state.payloadTab === 'native' || state.payloadTab === 'both';
    nativeFmtBtn.classList.toggle('hidden', !showFmtToggle);
    nativeFmtBtn.textContent = state.nativePretty ? '切回紧凑原文' : '格式化';

    function formatNativeDisplay() {
      if (!state.nativePretty) return natRaw;
      var parsed = safeParseNativeMessages(natRaw);
      return parsed ? JSON.stringify(parsed, null, 2) : natRaw;
    }

    if (state.payloadTab === 'enhanced') {
      payloadBody.appendChild(el('pre', { className: 'payload-box', text: enhRaw }));
      payloadNote.textContent = '发送一条 user 消息。摘要按完整提示词计算。';
    } else if (state.payloadTab === 'native') {
      payloadBody.appendChild(el('pre', { className: 'payload-box', text: formatNativeDisplay() }));
      var natNoteBase = '发送有序消息数组。摘要按紧凑 JSON 计算。';
      payloadNote.textContent = state.nativePretty
        ? natNoteBase + ' 当前为缩进排版视图，SHA-256 校验仍以紧凑原文为准。'
        : natNoteBase;
    } else {
      var dual = el('div', { className: 'payload-dual' }, [
        el('div', { className: 'payload-dual-col' }, [
          el('div', { className: 'payload-dual-label', text: 'Enhanced 单条 user 文本原文' }),
          el('pre', { className: 'payload-box', text: enhRaw })
        ]),
        el('div', { className: 'payload-dual-col' }, [
          el('div', { className: 'payload-dual-label', text: state.nativePretty ? 'Native 消息数组（缩进视图）' : 'Native 消息数组（紧凑原文）' }),
          el('pre', { className: 'payload-box', text: formatNativeDisplay() })
        ])
      ]);
      payloadBody.appendChild(dual);
      payloadNote.textContent = '两种输入来自同一回合。复制按钮只复制当前选中路线的输入。';
    }

    // Render Fictional Guesses (Active + Side Comparison)
    var guessLabel = document.getElementById('demoGuessRouteLabel');
    var guessText = document.getElementById('demoGuessText');
    var guessAltLabel = document.getElementById('demoGuessAltLabel');
    var guessAltText = document.getElementById('demoGuessAltText');

    if (isEnh) {
      guessLabel.textContent = 'Enhanced 示例预测';
      guessText.textContent = (item.enhanced && item.enhanced.guess) || '';
      guessAltLabel.textContent = 'Native 对照';
      guessAltText.textContent = (item.native && item.native.guess) || '';
    } else {
      guessLabel.textContent = 'Native 示例预测';
      guessText.textContent = (item.native && item.native.guess) || '';
      guessAltLabel.textContent = 'Enhanced 对照';
      guessAltText.textContent = (item.enhanced && item.enhanced.guess) || '';
    }

    if (isReconstruct) {
      guessLabel.textContent = '原输入的示例预测';
      payloadNote.textContent = '显示改变后的模型输入。下方预测取自原示例，页面没有重新调用模型。';
    }
    // Render Ground Truth Reveal
    var caseKey = item.id || String(state.caseIndex);
    var isRevealed = Boolean(state.revealedMap[caseKey]);
    var revealBtn = document.getElementById('demoRevealBtn');
    var actualBox = document.getElementById('demoActualBox');
    var actualText = document.getElementById('demoActualText');

    revealBtn.textContent = isRevealed ? '收起实际下一句' : '揭晓实际下一句';
    revealBtn.setAttribute('aria-expanded', isRevealed ? 'true' : 'false');
    actualBox.classList.toggle('hidden', !isRevealed);
    actualText.textContent = isRevealed ? item.actual : '';
    document.getElementById('demoActualNote').textContent = isRevealed ? item[state.route].note : '';
  }

  /* ---------- Event Wiring (Zero Inline Handlers) ---------- */
  function setRoute(nextRoute, syncPayloadTab) {
    state.route = nextRoute === 'native' ? 'native' : 'enhanced';
    if (syncPayloadTab && state.payloadTab !== 'both') {
      state.payloadTab = state.route;
    }
    renderFlowAll();
    renderDemo();
  }

  document.querySelectorAll('button[data-route]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      setRoute(btn.getAttribute('data-route'), true);
    });
  });

  document.querySelectorAll('[data-op]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      state.op = btn.getAttribute('data-op');
      renderFlowAll();
    });
  });

  document.querySelectorAll('#flowSvg .svg-node').forEach(function (g) {
    var id = g.getAttribute('data-node');
    g.addEventListener('click', function () {
      state.selectedNode = id;
      renderFlowAll();
    });
    g.addEventListener('keydown', function (ev) {
      if (ev.key === 'Enter' || ev.key === ' ') {
        ev.preventDefault();
        state.selectedNode = id;
        renderFlowAll();
      }
    });
  });

  document.getElementById('inspectorPrev').addEventListener('click', function () {
    var idx = NODE_ORDER.indexOf(state.selectedNode);
    state.selectedNode = NODE_ORDER[(idx - 1 + NODE_ORDER.length) % NODE_ORDER.length];
    renderFlowAll();
  });

  document.getElementById('inspectorNext').addEventListener('click', function () {
    var idx = NODE_ORDER.indexOf(state.selectedNode);
    state.selectedNode = NODE_ORDER[(idx + 1) % NODE_ORDER.length];
    renderFlowAll();
  });

  document.querySelectorAll('[data-jump-route]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      var targetRoute = btn.getAttribute('data-jump-route');
      setRoute(targetRoute, true);
      state.selectedNode = targetRoute === 'enhanced' ? 'history' : 'current';
      renderFlowAll();
      var flowEl = document.getElementById('flow');
      if (flowEl && flowEl.scrollIntoView) {
        flowEl.scrollIntoView({ behavior: 'smooth', block: 'start' });
      }
    });
  });

  document.querySelectorAll('[data-demo-route]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      setRoute(btn.getAttribute('data-demo-route'), true);
    });
  });

  document.querySelectorAll('[data-demo-mode]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      state.demoMode = btn.getAttribute('data-demo-mode');
      renderDemo();
    });
  });

  document.querySelectorAll('[data-payload-tab]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      state.payloadTab = btn.getAttribute('data-payload-tab');
      renderDemo();
    });
  });

  document.getElementById('demoNativeFmtBtn').addEventListener('click', function () {
    state.nativePretty = !state.nativePretty;
    renderDemo();
  });

  document.getElementById('demoCopyPayloadBtn').addEventListener('click', function () {
    var cases = getCases();
    if (!cases.length) return;
    var item = cases[state.caseIndex];
    var btn = document.getElementById('demoCopyPayloadBtn');
    var reduced = state.demoMode === 'reconstruct';
    var active = state.payloadTab === 'both' ? state.route : state.payloadTab;
    copyText(item[active][reduced ? 'reducedInput' : 'input'], btn, '复制原文');
  });

  document.getElementById('demoCopyGuessBtn').addEventListener('click', function () {
    var cases = getCases();
    if (!cases.length) return;
    var item = cases[state.caseIndex];
    var btn = document.getElementById('demoCopyGuessBtn');
    var guess = state.route === 'enhanced'
      ? ((item.enhanced && item.enhanced.guess) || '')
      : ((item.native && item.native.guess) || '');
    copyText(guess, btn, '复制候选');
  });

  document.getElementById('demoRevealBtn').addEventListener('click', function () {
    var cases = getCases();
    if (!cases.length) return;
    var item = cases[state.caseIndex];
    var key = item.id || String(state.caseIndex);
    state.revealedMap[key] = !state.revealedMap[key];
    renderDemo();
  });

  /* ---------- Initial Boot ---------- */
  renderFlowAll();
  renderDemo();
})();
