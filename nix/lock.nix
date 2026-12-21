# Reads suite.lock and turns each tool entry into a source tree, a version string and the
# absolute paths of its patch queue. Sources are fetched with builtins.fetchTree and the locked
# narHash, so evaluation stays pure and upstream recipes inside a source tree can be imported
# without import-from-derivation.
{ lib, root }:

let
  lock = builtins.fromTOML (builtins.readFile (root + "/suite.lock"));

  githubParts =
    repo:
    let
      match = builtins.match "https://github.com/([^/]+)/([^/]+)" repo;
    in
    if match == null then throw "suite.lock: not a GitHub URL: ${repo}" else match;

  fetchSource =
    name: entry:
    if entry.fetch == "git" then
      builtins.fetchTree {
        type = "git";
        url = entry.repo;
        inherit (entry) rev narHash;
        submodules = true;
        shallow = true;
      }
    else if entry.fetch == "github" then
      builtins.fetchTree {
        type = "github";
        owner = builtins.elemAt (githubParts entry.repo) 0;
        repo = builtins.elemAt (githubParts entry.repo) 1;
        inherit (entry) rev narHash;
      }
    else
      throw "suite.lock: tool ${name}: unknown fetch method ${entry.fetch}";

  # "v0.72-45-g943f06f6a" -> "0.72-45-g943f06f6a"; "yices-2.8.0-60-g..." -> "2.8.0-60-g...";
  # "z3-5.5.0-110-g..." -> "5.5.0-110-g..."; "v13_0-1709-g..." -> "13.0-1709-g...".
  versionOf =
    entry:
    let
      match = builtins.match "([A-Za-z0-9]*-)?v?([0-9].*)" entry.describe;
    in
    if match == null then
      "0-unstable-${entry.date}"
    else
      builtins.replaceStrings [ "_" ] [ "." ] (builtins.elemAt match 1);

  checkPatches =
    name: entry:
    map (
      patch:
      let
        path = root + "/patches/${name}/${patch}";
      in
      if builtins.pathExists path then path else throw "suite.lock: missing patch ${name}/${patch}"
    ) entry.patches;
in
{
  inherit lock;

  tools = lib.mapAttrs (
    name: entry:
    entry
    // {
      inherit name;
      src = fetchSource name entry;
      version = versionOf entry;
      shortRev = builtins.substring 0 9 entry.rev;
      patchFiles = checkPatches name entry;
    }
  ) lock.tools;
}
