const MESSAGES = {
  INVALID_CREDENTIALS: "로그인 아이디 또는 비밀번호가 틀렸습니다.",
  LOGIN_LOCKED: "로그인을 5번 연속 틀려 잠겼습니다. 15분 뒤에 다시 시도하세요.",
  UNAUTHORIZED: "로그인이 만료되었습니다. 다시 로그인하세요.",
  NOT_FOUND: "유저를 찾을 수 없습니다.",
};
const element = (id) => document.getElementById(id);
let user = null;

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
    if (response.ok) return data;
    if (response.status === 401) showLogin();
    showMessage(MESSAGES[data.code]);
  } catch {
    showMessage();
  } finally {
    document.querySelectorAll("button").forEach((button) => (button.disabled = false));
  }
}

function showMessage(text = "요청을 처리하지 못했습니다. 잠시 뒤 다시 시도하세요.") {
  element("message").textContent = text;
}

function showLogin() {
  showUser(null);
  element("search").reset();
  element("users").hidden = true;
  element("login").hidden = false;
}

function showUser(found) {
  user = found;
  element("user").hidden = !user;
  element("confirm").hidden = true;
  element("user-handle").textContent = user?.handle;
  element("user-name").textContent = user?.username;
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

element("login").addEventListener("submit", async (event) => {
  event.preventDefault();
  const credentials = { loginId: element("login-id").value, password: element("password").value };
  element("password").value = "";
  if (!(await request("POST", "/admin/login", credentials))) return;
  element("login").hidden = true;
  element("users").hidden = false;
  element("handle").focus();
});

element("search").addEventListener("submit", async (event) => {
  event.preventDefault();
  showUser(null);
  const found = await request("GET", `/admin/users/${encodeURIComponent(element("handle").value)}`);
  if (found) showUser(found);
});

element("suspend").addEventListener("click", () => {
  element("confirm-text").textContent = `${user.handle} 유저를 정지할까요?`;
  element("confirm").hidden = false;
  element("cancel").focus();
});

element("cancel").addEventListener("click", () => (element("confirm").hidden = true));
element("confirm-suspend").addEventListener("click", () => changeStatus("SUSPENDED"));
element("release").addEventListener("click", () => changeStatus("ACTIVE"));
element("logout").addEventListener("click", async () => {
  if (await request("POST", "/admin/logout")) showLogin();
});
