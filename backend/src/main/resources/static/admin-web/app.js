const MESSAGES = {
  INVALID_CREDENTIALS: "로그인 아이디 또는 비밀번호가 틀렸습니다.",
  LOGIN_LOCKED: "이 네트워크에서 로그인을 5번 틀려 잠겼습니다. 15분 뒤에 다시 시도하세요.",
  UNAUTHORIZED: "로그인이 만료되었습니다. 다시 로그인하세요.",
  NOT_FOUND: "대상을 찾을 수 없습니다.",
  TOPIC_EXISTS: "이미 주제가 있는 날짜입니다.",
};
const TARGETS = {
  POST: { label: "게시물", path: "/admin/posts" },
  COMMENT: { label: "댓글", path: "/admin/comments" },
  USER: { label: "유저" },
};
const SCREENS = ["users", "reports", "topics"];
const element = (id) => document.getElementById(id);
let user = null;
let reportCursor = null;

async function request(method, path, body) {
  element("message").textContent = "";
  document.querySelectorAll("button").forEach((button) => (button.disabled = true));
  try {
    const response = await fetch(path, {
      method,
      headers: { "Content-Type": "application/json" },
      body: body && JSON.stringify(body),
    });
    const data = await response.json();
    const changesTarget = method === "DELETE" || body?.hidden === false;
    const alreadyDeleted = changesTarget && data.code === "NOT_FOUND";
    if (response.ok || alreadyDeleted) return data;
    if (response.status === 401) showLogin();
    const invalidTopic = path === "/admin/topics" && data.code === "INVALID_REQUEST";
    showMessage(invalidTopic ? "제목은 1~100자로 입력하세요." : MESSAGES[data.code]);
  } catch {
    showMessage();
  } finally {
    document.querySelectorAll("button").forEach((button) => (button.disabled = false));
  }
}

function showMessage(text = "요청을 처리하지 못했습니다. 잠시 뒤 다시 시도하세요.") {
  element("message").textContent = text;
}

function showScreen(name) {
  element("message").textContent = "";
  element("login").hidden = name !== "login";
  element("menu").hidden = name === "login";
  SCREENS.forEach((screen) => {
    element(screen).hidden = screen !== name;
    element(`open-${screen}`).setAttribute("aria-current", screen === name);
  });
}

function showLogin() {
  showUser(null);
  clearReports();
  element("search").reset();
  element("topic").reset();
  showScreen("login");
}

function showUser(found) {
  user = found;
  element("user").hidden = !user;
  element("confirm").hidden = true;
  element("user-handle").textContent = user?.handle ?? "아이디 없음";
  element("user-name").textContent = user?.username;
  element("user-id").textContent = user?.userId;
  element("user-status").textContent = user?.status === "SUSPENDED" ? "정지됨" : "정상";
  element("suspend").hidden = user?.status === "SUSPENDED";
  element("release").hidden = user?.status !== "SUSPENDED";
}

async function changeStatus(status) {
  const changed = await request("PATCH", `/admin/users/${user.userId}`, { status });
  if (!changed) return;
  showUser(changed);
  showMessage(changed.status === "SUSPENDED" ? "유저를 정지했습니다." : "정지를 해제했습니다.");
}

function clearReports() {
  reportCursor = null;
  element("report-list").replaceChildren();
  element("more-reports").hidden = true;
  element("no-reports").hidden = true;
}

function showReportEnd() {
  element("more-reports").hidden = reportCursor === null;
  element("no-reports").hidden = reportCursor !== null || element("report-list").children.length > 0;
}

async function loadReports() {
  const cursor = reportCursor === null ? "" : `&cursor=${reportCursor}`;
  const page = await request("GET", `/admin/reports?status=OPEN${cursor}`);
  if (!page) return;
  reportCursor = page.nextCursor;
  element("report-list").append(...page.reports.map(createReportItem));
  showReportEnd();
}

function createReportItem(report) {
  const item = element("report").content.firstElementChild.cloneNode(true);
  const part = (name) => item.querySelector(`.${name}`);
  const { label, path } = TARGETS[report.targetType];
  item.dataset.target = `${report.targetType}/${report.targetId}`;
  part("target").textContent = label;
  part("text").textContent = report.targetDeleted ? "삭제됨" : (report.targetText ?? "글 없음");
  part("hidden-state").textContent = report.targetHidden ? "숨김" : "숨기지 않음";
  part("reason").textContent = report.reason;
  part("time").textContent = new Date(report.createdAt * 1000).toLocaleString("ko-KR");
  part("accept").hidden = Boolean(path);
  part("delete").hidden = !path;
  part("dismiss").addEventListener("click", () => closeReport(report, "DISMISSED"));
  part("accept").addEventListener("click", () => closeReport(report, "ACCEPTED"));
  part("confirm-delete").addEventListener("click", () => closeReport(report, "ACCEPTED"));
  part("cancel").addEventListener("click", () => (part("confirm").hidden = true));
  part("delete").addEventListener("click", () => {
    part("confirm").hidden = false;
    part("cancel").focus();
  });
  return item;
}

async function closeReport(report, status) {
  const { path } = TARGETS[report.targetType];
  if (path && !(await changeTarget(`${path}/${report.targetId}`, status))) return;
  if (!(await request("PATCH", `/admin/reports/${report.id}`, { status }))) return;
  const sameTarget = `[data-target="${report.targetType}/${report.targetId}"]`;
  element("report-list").querySelectorAll(sameTarget).forEach((item) => item.remove());
  showReportEnd();
  showMessage("신고를 처리했습니다.");
}

function changeTarget(path, status) {
  return status === "ACCEPTED" ? request("DELETE", path) : request("PATCH", path, { hidden: false });
}

element("login").addEventListener("submit", async (event) => {
  event.preventDefault();
  const credentials = { loginId: element("login-id").value, password: element("password").value };
  element("password").value = "";
  if (!(await request("POST", "/admin/login", credentials))) return;
  showScreen("users");
  element("handle").focus();
});

element("search").addEventListener("submit", async (event) => {
  event.preventDefault();
  showUser(null);
  const found = await request("GET", `/admin/users/${encodeURIComponent(element("handle").value)}`);
  if (found) showUser(found);
});

element("suspend").addEventListener("click", () => {
  element("confirm-text").textContent = `${user.handle ?? user.username} 유저를 정지할까요?`;
  element("confirm").hidden = false;
  element("cancel").focus();
});

element("cancel").addEventListener("click", () => (element("confirm").hidden = true));
element("confirm-suspend").addEventListener("click", () => changeStatus("SUSPENDED"));
element("release").addEventListener("click", () => changeStatus("ACTIVE"));
element("logout").addEventListener("click", async () => {
  if (await request("POST", "/admin/logout")) showLogin();
});

element("open-users").addEventListener("click", () => showScreen("users"));
element("open-topics").addEventListener("click", () => showScreen("topics"));
element("open-reports").addEventListener("click", () => {
  showScreen("reports");
  clearReports();
  loadReports();
});
element("more-reports").addEventListener("click", loadReports);

element("topic").addEventListener("submit", async (event) => {
  event.preventDefault();
  const topic = { topicDate: element("topic-date").value, title: element("topic-title").value };
  const created = await request("POST", "/admin/topics", topic);
  if (!created) return;
  element("topic").reset();
  showMessage(`${created.topicDate} 주제를 등록했습니다.`);
});
