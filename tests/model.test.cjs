const test = require("node:test"), assert = require("node:assert"), path = require("node:path")
const M = require(path.join(__dirname, "..", "Model.js"))

test("names", () => {
  for (const n of ["web", "a", "web-01"]) assert.ok(M.validName(n))
  for (const n of ["", "1a", "-a", "a-", "a b", "a;b", "<img>", "--all", "x".repeat(64), "a/b", "o:a"]) assert.ok(!M.validName(n), n)
})
test("markup-shaped instance names and unknown states are neutralised", () => {
  const r = M.parseInstances(JSON.stringify([
    { name: '<img src="https://example.invalid/t">', status: "Running" },
    { name: "ok", status: "<b>x</b>", type: "virtual-machine", config: { "image.description": "x".repeat(500) } }]))
  assert.equal(r.length, 1); assert.equal(r[0].status, "other"); assert.ok(r[0].vm); assert.equal(r[0].image.length, 80)
  assert.throws(() => M.parseInstances("{}"))
})
test("images filter architecture, aliases and bad values", () => {
  const img = (o) => Object.assign({ architecture: "x86_64", type: "container", aliases: [{ name: "debian/13/amd64" }, { name: "debian/13" }], properties: {} }, o)
  const r = M.parseImages(JSON.stringify([img({}), img({}), img({ architecture: "aarch64" }), img({ aliases: null }),
    img({ aliases: [{ name: "--evil" }] }), img({ type: "virtual-machine", properties: { "requirements.secureboot": "false" } })]), "x86_64")
  assert.deepEqual(r.map(i => [i.value, i.vm, i.noSecureBoot]), [["debian/13", false, false], ["debian/13", true, true]])
})
test("images keep only the latest release and drop cloud variants", () => {
  const img = (type, aliases, release, variant = "default") =>
    ({ architecture: "x86_64", type, aliases: aliases.map(name => ({ name })), properties: { release, variant } })
  const vm = (...a) => img("virtual-machine", ...a), c = (...a) => img("container", ...a)
  const r = M.parseImages(JSON.stringify([
    vm(["alpine/3.9"], "3.9"), vm(["alpine/3.24"], "3.24"), vm(["alpine/edge"], "edge"), vm(["alpine/3.24/tinycloud"], "3.24", "tinycloud"),
    vm(["debian/bookworm", "debian/12"], "bookworm"), vm(["debian/13"], "trixie"), vm(["debian/13/cloud"], "trixie", "cloud"), vm(["debian/14"], "forky"),
    vm(["ubuntu/noble", "ubuntu/24.04"], "noble"), vm(["ubuntu/26.10"], "stonking"), vm(["ubuntu/26.10/desktop"], "stonking", "desktop"),
    vm(["freebsd/15.1/zfs"], "15.1", "default+zfs"), vm(["freebsd/15.1"], "15.1", "default+ufs"), vm(["freebsd/15.1/cloud+zfs"], "15.1", "cloud+zfs"),
    vm(["gentoo/openrc"], "current", "openrc"), vm(["gentoo/systemd"], "current", "systemd"),
    vm(["voidlinux"], "current"), vm(["voidlinux/musl"], "current", "musl"),
    c(["debian/12"], "bookworm")]), "x86_64")
  assert.deepEqual(r.filter(i => i.vm).map(i => i.value), ["alpine/3.24", "debian/13", "freebsd/15.1", "gentoo/openrc", "gentoo/systemd",
    "ubuntu/26.10", "ubuntu/26.10/desktop", "voidlinux"])
  assert.deepEqual(r.filter(i => !i.vm).map(i => i.value), ["debian/12"])
})
test("create argv", () => {
  assert.deepEqual(M.createArgv({ name: "a", image: { value: "debian/13", vm: true, noSecureBoot: true }, cpu: "2", memory: "", disk: "20" }),
    ["incus", "launch", "images:debian/13", "local:a", "--quiet", "--vm", "-c", "limits.cpu=2", "-d", "root,size=20GiB", "-c", "security.secureboot=false"])
})
test("form errors", () => {
  const ok = { name: "a", image: { value: "debian/13" }, cpu: "1", memory: "1", disk: "" }
  assert.equal(M.formError(ok, []), "")
  assert.equal(M.formError(ok, ["a"]), "error.exists")
  assert.equal(M.formError({ ...ok, cpu: "1;x" }, []), "error.cpu")
  assert.equal(M.formError({ ...ok, image: null }, []), "error.image")
  assert.equal(M.formError({ ...ok, disk: "0" }, []), "error.disk")
})
test("actions", () => {
  assert.equal(M.actionArgv("remove", "--all"), null)
  assert.deepEqual(M.actionArgv("pause", "a"), ["incus", "pause", "local:a"])
  assert.ok(M.actionsFor("running", true).includes("forceStop"))
  assert.equal(M.errorText("Usage…\nError: \u001b[31mno <b>"), "no <b>")
  assert.equal(M.failureKind(1, "You don't have the needed permissions"), "denied")
})
test("create progress", () => {
  const op = (name, metadata) => ({ resources: { instances: ["/1.0/instances/" + name] }, metadata })
  const r = M.parseOperations(JSON.stringify({ running: [
    op("a", { download_progress: "rootfs: 11% (20.12MB/s)" }),
    op("b", { create_instance_from_image_unpack_progress: "Unpacking image: 63%" }),
    op("c", { create_instance_from_image_unpack_progress: "Unpacking image: 100%" }),
    op("d", {}), op("e?project=x", { download_progress: "metadata: 100% (900B/s)" }),
    op("f", { download_progress: "rootfs: 5% (<img src=x>)" }), op("<b>", {}), { resources: null }] }))
  assert.deepEqual(r, {
    a: { phase: "downloading", percent: 11, speed: "20.12MB/s" },
    b: { phase: "unpacking", percent: 63, speed: "" },
    c: { phase: "starting", percent: -1, speed: "" },
    d: { phase: "preparing", percent: -1, speed: "" },
    e: { phase: "preparing", percent: -1, speed: "" },
    f: { phase: "downloading", percent: 5, speed: "" } })
  assert.deepEqual(M.parseOperations("{}"), {})
  assert.equal(M.elapsed(65.9), "1:05")
})
