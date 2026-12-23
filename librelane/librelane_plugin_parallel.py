"""Run the independent steps of LibreLane's Classic flow at the same time.

Copy this file into the project directory (LibreLane imports every librelane_plugin_*
module of the directory it runs in) and set "flow": "ParallelClassic" in the "meta" block of
the configuration. Everything else, "substituting_steps" included, stays as it is. Written
for LibreLane 3.1.0.dev4; also used with 3.1.0rc2.

How the result stays that of the serial flow:
  * Every step gets the folder number it would have in the serial flow, before anything runs.
  * A step starts as soon as the steps it depends on are done. Steps this file does not know
    (KNOWN below) wait for all steps before them, and all steps after them wait for them.
  * The state is put together in the order of the flow ("commit"): each step's own changes on
    top of those of all steps before it. Only then state_in.json and state_out.json get their
    final contents. So the committed part of a run is always a run the serial flow could have
    written, and the newest state_out.json is that of its last step.
  * Every view and every metric a step reads is recorded. At the commit the values read are
    compared with those of the serial order. If one differs, the step runs again. KNOWN can
    therefore cost time when it is wrong, but not change what a step gets from the state.

Environment variables:
  LIBRELANE_PARALLEL=0          the serial flow, unchanged
  LIBRELANE_PARALLEL_RESUME=1   go on with a run that was cut (same command as before,
                                without --overwrite)
  LIBRELANE_PARALLEL_THREADS=N  thread budget (default: the threads of the machine)
  LIBRELANE_PARALLEL_MEM_GB=N   memory budget (default: 85 % of the memory of the machine)
  LIBRELANE_PARALLEL_COST=JSON  other estimates, e.g. {"Magic.DRC": {"mem": 4, "cpu": 1}}

Part of SequentialFlow.run of LibreLane (Apache License 2.0) is repeated here.
"""

import contextlib
import glob
import hashlib
import json
import os
import shutil
import threading
import time
from collections import Counter
from concurrent.futures import Future
from decimal import Decimal

import psutil
from librelane.common import Filter, slugify
from librelane.common.generic_dict import GenericDictEncoder, GenericImmutableDict
from librelane.flows import Flow, FlowError, FlowException
from librelane.flows.classic import Classic
from librelane.logging import info, success, verbose, warn
from librelane.state import DesignFormat, State
from librelane.steps import DeferredStepError, StepError, StepException, tclstep

JOURNAL = "parallel"  # directory in the run directory; no digit in front, LibreLane ignores it
ASIDE = ".uncommitted"

# Steps that may run beside others: average threads, peak memory (GB, with a margin) and
# seconds (two significant digits), from a full run of a design of about 36,000 cells. What a
# step reads and writes comes from its class (inputs, outputs); "reads" and "writes" add what
# the class does not say. The seconds only order the waiting steps (longest first).
KNOWN = {
    "Verilator.Lint": dict(cpu=1, mem=2, secs=130),
    "Yosys.JsonHeader": dict(cpu=1, mem=1, secs=95),
    "Yosys.Synthesis": dict(cpu=2, mem=2, secs=970),
    "OpenROAD.CheckSDCFiles": dict(cpu=1, mem=0.2, secs=1),
    "OpenROAD.CheckMacroInstances": dict(cpu=1, mem=0.5, secs=3),
    "OpenROAD.STAPrePNR": dict(cpu="corners", mem=1.5, secs=52),
    "OpenROAD.Floorplan": dict(cpu=1, mem=0.5, secs=7),
    "OpenROAD.STAMidPNR": dict(cpu=3, mem=2, secs=60),
    "OpenROAD.RepairDesignPostGPL": dict(cpu=1, mem=1, secs=59),
    "Odb.ManualGlobalPlacement": dict(cpu=1, mem=0.5, secs=3),
    "OpenROAD.DetailedPlacement": dict(cpu=1, mem=0.5, secs=9),
    "OpenROAD.CTS": dict(cpu=2, mem=1, secs=51),
    "OpenROAD.ResizerTimingPostCTS": dict(cpu=5, mem=3, secs=6900),
    "OpenROAD.GlobalRouting": dict(cpu=2, mem=1.5, secs=42),
    "OpenROAD.CheckAntennas": dict(cpu=4, mem=0.5, secs=8),
    "OpenROAD.RepairDesignPostGRT": dict(cpu=3, mem=2, secs=280),
    "OpenROAD.ResizerTimingPostGRT": dict(cpu=5, mem=3, secs=4100),
    "OpenROAD.DetailedRouting": dict(cpu=7, mem=4, secs=3700),
    "Odb.RemoveRoutingObstructions": dict(cpu=1, mem=0.5, secs=2),
    "Odb.ReportDisconnectedPins": dict(cpu=1, mem=0.5, secs=3),
    "Odb.ReportWireLength": dict(cpu=1, mem=0.5, secs=2),
    "OpenROAD.FillInsertion": dict(cpu=1, mem=0.5, secs=9),
    "Odb.CellFrequencyTables": dict(cpu=1, mem=0.5, secs=4),
    "OpenROAD.RCX": dict(cpu=1, mem=1, secs=15),
    "OpenROAD.STAPostPNR": dict(cpu="corners", mem=2.5, secs=2300),
    "OpenROAD.IRDropReport": dict(cpu=1, mem=2, secs=110),
    "Magic.StreamOut": dict(cpu=1, mem=1, secs=73),
    "KLayout.StreamOut": dict(cpu=1, mem=1, secs=5),
    "KLayout.Render": dict(cpu=1, mem=1, secs=4, writes=("klayout_render",)),
    "Magic.WriteLEF": dict(cpu=1, mem=3, secs=130),
    "Odb.CheckDesignAntennaProperties": dict(cpu=1, mem=0.5, secs=2),
    "KLayout.XOR": dict(cpu=4, mem=4, secs=60),
    "Magic.DRC": dict(cpu=1, mem=3, secs=5200),
    "KLayout.DRC": dict(cpu=2, mem=6, secs=910),
    "KLayout.Density": dict(cpu=2, mem=3, secs=60),
    "KLayout.Antenna": dict(cpu=2, mem=3, secs=60),
    "Magic.SpiceExtraction": dict(cpu=1, mem=1.5, secs=65),
    "Netgen.LVS": dict(cpu=1, mem=1, secs=27),
}

# Checks that only read the state and change nothing: they run when all steps before them are
# committed, and no known step waits for them.
CHECKS = ("Checker.",)

WAITING, RUNNING, DONE, COMMITTED = "waiting", "running", "done", "committed"


class _StepThread(threading.Thread):
    """The thread of one step."""


class _ThreadingForTclSteps:
    """LibreLane writes a step's settings to _env.tcl in the main thread and to
    _env_<thread>.tcl in others. A step's own thread counts as its main thread here, so that
    the file has the name it has in the serial flow."""

    def __getattr__(self, name):
        return getattr(threading, name)

    @staticmethod
    def main_thread():
        current = threading.current_thread()
        return current if isinstance(current, _StepThread) else threading.main_thread()


if hasattr(tclstep, "threading"):
    tclstep.threading = _ThreadingForTclSteps()


def _dumps(value) -> str:
    return json.dumps(value, cls=GenericDictEncoder, sort_keys=False)


def _plain(value):
    """The value as it comes back from a JSON file, for comparisons across a restart."""
    return json.loads(_dumps(value))


def _write(path: str, text: str) -> None:
    """Write a file so that a cut leaves either the old or the new one."""
    temporary = f"{path}.tmp"
    with open(temporary, "w", encoding="utf8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(temporary, path)


def _sync_tree(directory: str) -> None:
    for base, _, names in os.walk(directory):
        for name in names:
            path = os.path.join(base, name)
            if os.path.isfile(path) and not os.path.islink(path):
                with contextlib.suppress(OSError):
                    fd = os.open(path, os.O_RDONLY)
                    try:
                        os.fsync(fd)
                    finally:
                        os.close(fd)


def _files(value):
    """All paths in a view: a path, a list or a dictionary of them."""
    if isinstance(value, dict):
        for v in value.values():
            yield from _files(v)
    elif isinstance(value, (list, tuple)):
        for v in value:
            yield from _files(v)
    elif value is not None:
        yield str(value)


class _UncommittedState(State):
    """A state that lacks steps still running. Its files must never be taken for a real one."""

    def dumps(self, **kwargs) -> str:
        return json.dumps({"incomplete state of a parallel flow, not to be used": "/nonexistent"})


class _Reads:
    """What a step read from its state."""

    def __init__(self, data=None):
        data = data or {}
        self.views = dict(data.get("views", {}))
        self.metrics = dict(data.get("metrics", {}))
        self.all_views = data.get("all_views")
        self.all_metrics = data.get("all_metrics")
        self.lock = threading.Lock()
        # Values are compared as JSON text (a NaN differs from itself).

    def note(self, where, key, value):
        with self.lock:
            where.setdefault(str(key), _plain(value))

    def as_dict(self):
        with self.lock:
            return {
                "views": dict(self.views),
                "metrics": dict(self.metrics),
                "all_views": self.all_views,
                "all_metrics": self.all_metrics,
            }

    def differences(self, state: State):
        """Names of what the step would have read otherwise in this state."""
        found = [
            f"view {k}" for k, v in self.views.items() if _dumps(state.get(k)) != _dumps(v)
        ] + [f"metric {k}" for k, v in self.metrics.items()
             if _dumps(state.metrics.get(k)) != _dumps(v)]
        if self.all_views is not None and self.all_views != _dumps(state.to_raw_dict(False)):
            found.append("all views")
        if self.all_metrics is not None and self.all_metrics != _dumps(
            state.metrics.to_raw_dict()
        ):
            found.append("all metrics")
        return found


class _TracedMetrics(GenericImmutableDict):
    def __init__(self, copying, reads):
        object.__setattr__(self, "_reads", None)
        super().__init__(copying)
        object.__setattr__(self, "_whole", _dumps(super().to_raw_dict()))
        object.__setattr__(self, "_reads", reads)

    def _all(self):
        if self._reads is not None:
            self._reads.all_metrics = self._whole

    def __getitem__(self, key):
        value = GenericImmutableDict.to_raw_dict(self).get(key)
        if self._reads is not None:
            self._reads.note(self._reads.metrics, key, value)
        return super().__getitem__(key)

    def __iter__(self):
        self._all()
        return super().__iter__()

    def __len__(self):
        self._all()
        return super().__len__()

    def keys(self):
        self._all()
        return super().keys()

    def values(self):
        self._all()
        return super().values()

    def items(self):
        self._all()
        return super().items()

    def to_raw_dict(self):
        self._all()
        return super().to_raw_dict()


class _TracedState(State):
    def __init__(self, copying: State, reads: _Reads):
        object.__setattr__(self, "_reads", None)
        super().__init__(copying, metrics=copying.metrics)
        object.__setattr__(self, "_whole", _dumps(copying.to_raw_dict(False)))
        object.__setattr__(self, "metrics", _TracedMetrics(copying.metrics, reads))
        object.__setattr__(self, "_reads", reads)

    def _all(self):
        if self._reads is not None:
            self._reads.all_views = self._whole

    def __getitem__(self, key):
        if self._reads is not None:
            name = key.id if isinstance(key, DesignFormat) else key
            self._reads.note(self._reads.views, name, json.loads(self._whole).get(name))
        return super().__getitem__(key)

    def __iter__(self):
        self._all()
        return super().__iter__()

    def __len__(self):
        self._all()
        return super().__len__()

    def keys(self):
        self._all()
        return super().keys()

    def values(self):
        self._all()
        return super().values()

    def items(self):
        self._all()
        return super().items()

    def to_raw_dict(self, metrics: bool = True):
        self._all()
        return super().to_raw_dict(metrics)

    def copy(self):
        self._all()
        return State(self, metrics=self.metrics)


class _Cancelled(RuntimeError):
    pass


class _Job:
    """One step of the flow with its place in the order."""

    def __init__(self, index, step, directory):
        self.index, self.step, self.dir = index, step, directory
        self.id = step.id
        self.impl = type(step).get_implementation_id()
        self.kind = "barrier"
        self.reads_declared, self.writes_declared = set(), set()
        self.cpu, self.mem, self.secs = 0.0, 0.0, 0
        self.deps = set()
        self.config_sha = hashlib.sha256(
            _dumps(step.config.to_raw_dict()).encode("utf8")
        ).hexdigest()
        self.reset()

    def reset(self):
        self.status = WAITING
        self.updates = None  # (views, metrics)
        self.deferred = None
        self.error = None
        self.reads = _Reads()
        self.processes = []
        self.cancelled = False
        self.thread = None
        self.complete = False  # started with the committed state, as in the serial flow
        self.start = self.end = 0.0


def _home_module(cls) -> str:
    """The module that defines the step with this implementation ID."""
    impl = cls.get_implementation_id()
    for base in cls.__mro__:
        if base.__dict__.get("id") == impl:
            return base.__module__
    return cls.__module__


class ParallelMixin:
    """Put in front of a SequentialFlow class: class X(ParallelMixin, Classic)."""

    # ----- before LibreLane looks at the run directory

    def start(self, with_initial_state=None, tag=None, last_run=False, _force_run_dir=None,
              _no_load_previous_steps=False, *, overwrite=False, **kwargs):
        run_dir = _force_run_dir
        if run_dir is None and tag is not None:
            run_dir = os.path.join(self.design_dir, "runs", tag)
        if run_dir is None and last_run:
            runs = glob.glob(os.path.join(self.design_dir, "runs", "*"))
            run_dir = max(runs, key=os.path.getmtime) if runs else None
        if run_dir is not None and not overwrite:
            self._set_aside_uncommitted(os.path.abspath(run_dir))
        return super().start(with_initial_state, tag, last_run, _force_run_dir,
                             _no_load_previous_steps, overwrite=overwrite, **kwargs)

    @staticmethod
    def _set_aside_uncommitted(run_dir):
        """After a cut: hide states of steps that were not committed. LibreLane goes on from
        the newest state_out.json, and one of these would lack the steps still running."""
        for plan_path in glob.glob(os.path.join(run_dir, JOURNAL, "plan-*", "plan.json")):
            with open(plan_path, encoding="utf8") as f:
                plan = json.load(f)
            for entry in plan["steps"]:
                name = entry["dir"]
                if name is None or os.path.exists(
                    os.path.join(os.path.dirname(plan_path), f"{name}.committed")
                ):
                    continue
                for path in glob.glob(
                    os.path.join(run_dir, name, "**", "state_out.json"), recursive=True
                ):
                    os.replace(path, path + ASIDE)

    # ----- the plan

    def _resolve(self, wanted, step_ids, multiple=False):
        if wanted is None:
            return None
        ids = list(Filter([wanted.lower()]).filter(step_ids))
        if not ids:
            raise FlowException(
                f"Failed to process '{wanted}': no step(s) with ID '{wanted}' found in flow."
            )
        if multiple:
            return [step_ids[i] for i in ids]
        if len(ids) > 1:
            raise FlowException(f"{wanted} matched multiple steps.")
        return step_ids[ids[0]]

    def _executed(self, frm, to, skip):
        """For every step of the flow: does it run? (the rules of SequentialFlow.run)"""
        step_ids = {cls.id.lower(): cls.id for cls in reversed(self.Steps)}
        frm, to = self._resolve(frm, step_ids), self._resolve(to, step_ids)
        skipped = [i for s in skip or () for i in self._resolve(s, step_ids, True)]
        gates = {}
        for key, names in self.gating_config_vars.items():
            matches = [key] if key in step_ids.values() else Filter([key]).filter(
                step_ids.values())
            for i in matches:
                gates[i] = names
        executing, result = frm is None, []
        for cls in self.Steps:
            executing = executing or cls.id == frm
            closed = [v for v in gates.get(cls.id, ()) if not self.config[v]]
            for _ in closed:
                info(f"Gating variable for step '{cls.id}' set to 'False'- the step will be "
                     "skipped.")
            result.append(executing and cls.id not in skipped and not closed)
            if to is not None and to == cls.id:
                executing = False
        return result, {"frm": frm, "to": to, "skip": skipped}

    def _classify(self, job, costs):
        cls = type(job.step)
        module = _home_module(cls)
        traits = getattr(cls, "parallel", None)  # a step of the project may declare itself
        if traits is None and module.startswith("librelane.steps."):
            if job.impl.startswith(CHECKS):
                job.kind = "check"
                return
            traits = KNOWN.get(job.impl)
        if traits is None:
            return
        traits = {**traits, **costs.get(job.impl, {})}
        job.kind = "known"
        job.reads_declared = {f.id for f in cls.inputs} | set(traits.get("reads", ()))
        job.writes_declared = {f.id for f in cls.outputs} | set(traits.get("writes", ()))
        job.cpu, job.mem = traits.get("cpu", 1), float(traits.get("mem", 1))
        job.secs = traits.get("secs", 0)
        if job.cpu == "corners":  # one process per corner, STA_THREADS of them at a time
            at_once = min(len(job.step.config["STA_CORNERS"]),
                          job.step.config["STA_THREADS"] or os.cpu_count() or 1)
            job.cpu, job.mem = at_once, job.mem * at_once

    @staticmethod
    def _dependencies(jobs):
        for job in jobs:
            for earlier in jobs[: job.index]:
                if (
                    job.kind != "known"
                    or earlier.kind == "barrier"
                    or earlier.writes_declared & job.reads_declared
                ):
                    job.deps.add(earlier.index)

    # ----- running

    def run(self, initial_state, frm=None, to=None, skip=None, reproducible=None, **kwargs):
        if os.getenv("LIBRELANE_PARALLEL", "1") == "0" or reproducible is not None:
            info("Parallel flow: switched off, the steps run one after another.")
            return super().run(initial_state, frm=frm, to=to, skip=skip,
                               reproducible=reproducible, **kwargs)

        costs = json.loads(os.getenv("LIBRELANE_PARALLEL_COST") or "{}")
        self._cpu_budget = float(os.getenv("LIBRELANE_PARALLEL_THREADS") or os.cpu_count() or 1)
        self._mem_budget = float(os.getenv("LIBRELANE_PARALLEL_MEM_GB")
                                 or psutil.virtual_memory().total * 0.85 / 1e9)
        executed, arguments = self._executed(frm, to, skip)
        self.progress_bar.set_max_stage_count(len(self.Steps))
        info("Starting…")

        prefix = self.progress_bar.get_ordinal_prefix().rstrip("-")
        ordinal, width = int(prefix), len(prefix)
        plan = {"steps": [], "arguments": arguments, "ordinal": ordinal,
                "initial_state": json.loads(initial_state.dumps())}
        jobs = []
        for cls, runs in zip(self.Steps, executed):
            step = cls(config=self.config, state_in=initial_state)
            name = None
            if runs:
                name = f"{str(ordinal).zfill(width)}-{slugify(step.id)}"
                ordinal += 1
                jobs.append(_Job(len(jobs), step, name))
            else:
                info(f"Skipping step '{step.name}'…")
            plan["steps"].append({"id": cls.id, "dir": name})

        self._lock = threading.Lock()
        self._changed = threading.Event()
        self._timeline = []
        initial_state, resumed = self._open_journal(plan, jobs, initial_state)
        for job in jobs:
            self._classify(job, costs)
        self._dependencies(jobs)
        if resumed:
            self._load_journal(jobs)

        state, deferred = initial_state, []
        try:
            state, deferred = self._loop(jobs, initial_state)
        finally:
            self._cancel([j for j in jobs if j.status == RUNNING])
            self._write_timeline()

        for _ in range(len(self.Steps) - len(jobs)):
            self.progress_bar.end_stage(increment_ordinal=False)
        try:
            state.save_snapshot(os.path.join(self.run_dir, "final"))
        except Exception as e:
            raise FlowException(f"Failed to save final views: {e}")
        if deferred:
            raise FlowError(
                "One or more deferred errors were encountered:\n" + "\n".join(deferred)
            )
        success("Flow complete.")
        return state, [job.step for job in jobs]

    def _loop(self, jobs, state):
        """Start what can start, commit in order, until all steps are committed."""
        deferred, head = [], 0
        while head < len(jobs):
            self._changed.clear()
            job = jobs[head]
            if job.status == DONE:
                wrong = [] if job.complete else job.reads.differences(state)
                if wrong:
                    warn(f"Parallel flow: '{job.id}' started with other values than in the "
                         f"serial order ({', '.join(wrong[:5])}); it runs again.")
                    self._invalidate(jobs, job)
                    continue
                if job.error is not None:
                    self._stop_after_error(jobs, job, state)
                state = self._commit(job, state)
                if job.deferred is not None:
                    deferred.append(job.deferred)
                head += 1
                continue
            self._start_ready(jobs, head, state)
            # Looked at again every second: the free memory changes without a step ending.
            self._changed.wait(timeout=1.0)
        return state, deferred

    def _start_ready(self, jobs, head, committed_state):
        limit = min((j.index for j in jobs if j.error is not None), default=len(jobs))
        with self._lock:
            running = [j for j in jobs if j.status == RUNNING]
        ready = [
            j for j in jobs[head:limit]
            if j.status == WAITING
            and all(jobs[d].status in (DONE, COMMITTED) for d in j.deps)
            and (j.kind == "known" or j.index == head)
        ]
        ready.sort(key=lambda j: (j.index != head or j.kind == "known", -j.secs, j.index))
        for job in ready:
            if running and job.kind != "check" and not self._fits(job, running):
                continue
            self._launch(jobs, job, head, committed_state)
            running.append(job)

    def _fits(self, job, running):
        if sum(j.cpu for j in running) + job.cpu > self._cpu_budget:
            return False
        if sum(j.mem for j in running) + job.mem > self._mem_budget:
            return False
        # What the running steps may still take, against what the machine has now.
        to_come = sum(max(0.0, j.mem - self._resident(j)) for j in running)
        return psutil.virtual_memory().available / 1e9 - to_come >= job.mem

    @staticmethod
    def _resident(job):
        total = 0
        for process in list(job.processes):
            with contextlib.suppress(psutil.Error):
                for p in [process, *process.children(recursive=True)]:
                    with contextlib.suppress(psutil.Error):
                        total += p.memory_info().rss
        return total / 1e9

    def _launch(self, jobs, job, head, committed_state):
        complete = job.complete = job.index == head
        state = committed_state
        if not complete:
            for earlier in jobs[head: job.index]:
                if earlier.status == DONE and earlier.updates is not None:
                    state = self._apply(state, earlier)
            state = _UncommittedState(state, metrics=state.metrics)
        directory = os.path.join(self.run_dir, job.dir)
        if os.path.exists(directory):
            self._keep_old(directory)
        with contextlib.suppress(FileNotFoundError):
            os.remove(os.path.join(self._journal_dir, f"{job.dir}.committed"))
        job.status, job.start = RUNNING, time.time()
        step = job.step
        step.state_in = Future()
        step.state_in.set_result(state)
        self._instrument(job, trace=job.kind == "known")
        job.thread = _StepThread(
            target=self._work, args=(job, directory), name=job.id, daemon=True
        )
        self.progress_bar.start_stage(
            " + ".join(j.step.name for j in jobs if j.status == RUNNING)
        )
        job.thread.start()

    def _instrument(self, job, trace):
        """Record the step's own changes, what it reads and its processes."""
        step = job.step
        for name in ("run", "run_subprocess"):
            step.__dict__.pop(name, None)
        original_run, original_subprocess = step.run, step.run_subprocess

        def run(state_in, **kwargs):
            plain = step.state_in
            if trace:
                state_in = _TracedState(state_in, job.reads)
                step.state_in = Future()
                step.state_in.set_result(state_in)
            try:
                views, metrics = original_run(state_in, **kwargs)
            finally:
                step.state_in = plain
            views = {(k.id if isinstance(k, DesignFormat) else k): v for k, v in views.items()}
            job.updates = (views, dict(metrics))
            return views, metrics

        def run_subprocess(cmd, *args, **kwargs):
            popen = kwargs.pop("_popen_callable", psutil.Popen)

            def open_process(*a, **k):
                with self._lock:
                    if job.cancelled:
                        raise _Cancelled(job.id)
                    process = popen(*a, **k)
                    job.processes.append(process)
                return process

            return original_subprocess(cmd, *args, _popen_callable=open_process, **kwargs)

        step.run, step.run_subprocess = run, run_subprocess

    def _work(self, job, directory):
        error = deferred = None
        try:
            job.step.start(toolbox=self.toolbox, step_dir=directory)
        except DeferredStepError as e:
            deferred, job.updates = str(e), None
        except BaseException as e:  # judged when the step's turn comes
            error, job.updates = e, None
        try:
            # Also when the step was cancelled just as it ended.
            state_out = os.path.join(directory, "state_out.json")
            if os.path.exists(state_out):
                os.replace(state_out, state_out + ASIDE)
            if error is None and not job.cancelled:
                _sync_tree(directory)
                job.deferred = deferred
                self._journal(job)
        except BaseException as e:
            error = error or e
        with self._lock:
            job.end = time.time()
            if not job.cancelled:
                job.error, job.deferred, job.status = error, deferred, DONE
                self._timeline.append((job.dir, job.start, job.end))
        self._changed.set()

    @staticmethod
    def _apply(state, job):
        views, metrics = job.updates
        return State(state, overrides=views,
                     metrics=GenericImmutableDict(state.metrics, overrides=metrics))

    def _commit(self, job, state):
        """Write the step's state files as the serial flow would have written them."""
        directory = os.path.join(self.run_dir, job.dir)
        step = job.step
        for name in ("run", "run_subprocess"):
            step.__dict__.pop(name, None)
        step.step_dir = directory
        step.state_in = Future()
        step.state_in.set_result(state)
        _write(os.path.join(directory, "state_in.json"), state.dumps())
        # The mark comes first: a state_out.json without it would be set aside after a cut.
        _write(os.path.join(self._journal_dir, f"{job.dir}.committed"), "")
        if job.updates is not None:
            state = self._apply(state, job)
            step.state_out = state
            path = os.path.join(directory, "state_out.json")
            _write(path, state.dumps())
            # LibreLane goes on from the newest one: make the times strictly increasing.
            self._last_time = max(getattr(self, "_last_time", 0) + 1_000_000, time.time_ns())
            os.utime(path, ns=(self._last_time, self._last_time))
        with contextlib.suppress(FileNotFoundError):
            os.remove(os.path.join(directory, "state_out.json" + ASIDE))
        job.status = COMMITTED
        self.progress_bar.end_stage(increment_ordinal=True)
        return state

    # ----- errors, repeated steps

    def _cancel(self, jobs):
        """End the processes of these running steps, and wait for their threads."""
        with self._lock:
            for job in jobs:
                job.cancelled = True
            processes = [p for job in jobs for p in job.processes]
        tree = []
        for process in processes:
            with contextlib.suppress(psutil.Error):
                tree += [*process.children(recursive=True), process]
        for process in tree:
            with contextlib.suppress(psutil.Error):
                process.terminate()
        _, alive = psutil.wait_procs(tree, timeout=5)
        for process in alive:
            with contextlib.suppress(psutil.Error):
                process.kill()
        for job in jobs:
            if job.thread is not None:
                job.thread.join(timeout=60)
                if job.thread.is_alive():
                    warn(f"Parallel flow: step '{job.id}' did not end within a minute.")

    def _stop_after_error(self, jobs, job, state):
        """The first error in the order of the flow: end as the serial flow does."""
        later = [j for j in jobs if j.index > job.index and j.status in (RUNNING, DONE)]
        self._cancel([j for j in later if j.status == RUNNING])
        if later:
            info("Parallel flow: these later steps had been started already; their folders "
                 "have no state_out.json: " + ", ".join(j.dir for j in later))
        with contextlib.suppress(FileNotFoundError):
            os.remove(os.path.join(self.run_dir, job.dir, "state_out.json" + ASIDE))
        if os.path.isdir(os.path.join(self.run_dir, job.dir)):
            _write(os.path.join(self.run_dir, job.dir, "state_in.json"), state.dumps())
        error = job.error
        if isinstance(error, StepException):
            raise FlowException(str(error)) from None
        if isinstance(error, StepError):
            raise FlowError(str(error)) from None
        raise error

    def _invalidate(self, jobs, job):
        """Forget the results of a step and of all that used them."""
        affected = {job.index}
        for later in jobs[job.index + 1:]:
            if later.status in (RUNNING, DONE) and (
                later.deps & affected or self._read_from(later, [jobs[i] for i in affected])
            ):
                affected.add(later.index)
        chosen = [jobs[i] for i in sorted(affected)]
        self._cancel([j for j in chosen if j.status == RUNNING])
        for j in chosen:
            with contextlib.suppress(FileNotFoundError):
                os.remove(os.path.join(self._journal_dir, f"{j.dir}.json"))
            j.reset()

    def _read_from(self, job, sources):
        folders = tuple(os.path.join(self.run_dir, s.dir) + os.sep for s in sources)
        reads = job.reads.as_dict()
        if reads["all_views"] is not None:
            return True
        return any(os.path.abspath(p).startswith(folders)
                   for v in reads["views"].values() for p in _files(v))

    def _keep_old(self, directory):
        """The folder of a step that did not finish or runs again: moved away, not deleted."""
        base = os.path.join(self._journal_dir, "old", os.path.basename(directory))
        number = 1
        while os.path.exists(f"{base}.{number}"):
            number += 1
        os.makedirs(os.path.dirname(base), exist_ok=True)
        for path in glob.glob(os.path.join(directory, "**", "state_out.json"), recursive=True):
            os.replace(path, path + ASIDE)
        shutil.move(directory, f"{base}.{number}")

    # ----- the journal, for going on after a cut

    def _open_journal(self, plan, jobs, initial_state):
        root = os.path.join(self.run_dir, JOURNAL)
        if os.getenv("LIBRELANE_PARALLEL_RESUME", "0") == "1":
            plans = sorted(glob.glob(os.path.join(root, "plan-*", "plan.json")),
                           key=lambda p: int(os.path.basename(os.path.dirname(p))[5:]))
            if plans:
                with open(plans[-1], encoding="utf8") as f:
                    old = json.load(f)
                same = (
                    old["arguments"] == plan["arguments"]
                    and [(s["id"], s["dir"] is None) for s in old["steps"]]
                    == [(s["id"], s["dir"] is None) for s in plan["steps"]]
                )
                if same:
                    self._journal_dir = os.path.dirname(plans[-1])
                    names = [s["dir"] for s in old["steps"] if s["dir"] is not None]
                    for job, name in zip(jobs, names):
                        job.dir = name
                    return State.loads(json.dumps(old["initial_state"])), True
                warn("Parallel flow: the last run in this directory had other steps or other "
                     "--from/--to/--skip; nothing of it is used, the flow starts anew.")
        self._journal_dir = os.path.join(root, f"plan-{plan['ordinal']}")
        if os.path.exists(self._journal_dir):  # a plan of which no step made a folder
            shutil.rmtree(self._journal_dir)
        os.makedirs(self._journal_dir)
        _write(os.path.join(self._journal_dir, "plan.json"), json.dumps(plan, indent=1))
        return initial_state, False

    @staticmethod
    def _size(path):
        """None if there is no such file (a step can name a view that it did not write)."""
        return os.path.getsize(path) if os.path.isfile(path) else None

    def _journal(self, job):
        """Note a finished step: its changes, what it read, the sizes of its files."""
        views, metrics = job.updates or ({}, {})
        entry = {
            "id": job.id,
            "config": job.config_sha,
            "failed_check": job.deferred,
            "updates": None if job.updates is None else {
                "views": _plain(views), "metrics": _plain(metrics)},
            # JSON turns Decimal("0.0") into 0; metrics.csv shows the difference.
            "decimals": {k: str(v) for k, v in metrics.items() if isinstance(v, Decimal)},
            "reads": job.reads.as_dict(),
            "sizes": {p: self._size(p) for v in views.values() for p in _files(v)},
        }
        _write(os.path.join(self._journal_dir, f"{job.dir}.json"), json.dumps(entry, indent=1))

    def _load_journal(self, jobs):
        kept, dropped = [], []
        for job in jobs:
            path = os.path.join(self._journal_dir, f"{job.dir}.json")
            if not os.path.isfile(path):
                continue
            with open(path, encoding="utf8") as f:
                entry = json.load(f, parse_float=Decimal)
            job.reads = _Reads(json.loads(open(path, encoding="utf8").read())["reads"])
            again = [jobs[i] for i in range(job.index) if jobs[i].status == WAITING]
            usable = (
                entry["id"] == job.id
                and entry["config"] == job.config_sha
                and all(jobs[d].status == DONE for d in job.deps)
                and not (again and self._read_from(job, again))
                and all(self._size(p) == size for p, size in entry["sizes"].items())
                and os.path.isdir(os.path.join(self.run_dir, job.dir))
            )
            if not usable:
                dropped.append(job.dir)
                job.reset()
                continue
            job.status = DONE
            job.deferred = entry["failed_check"]
            if entry["updates"] is not None:
                state = State.load({**entry["updates"]["views"]}, validate_path=False)
                metrics = entry["updates"]["metrics"]
                metrics.update({k: Decimal(v) for k, v in entry["decimals"].items()})
                job.updates = ({k: state[k] for k in state}, metrics)
            kept.append(job.dir)
        info(f"Parallel flow: going on with the cut run, {len(kept)} finished steps are kept.")
        if dropped:
            info("Parallel flow: finished but to be repeated (configuration, files or an "
                 "earlier step changed): " + ", ".join(dropped))

    def _write_timeline(self):
        if not self._timeline:
            return
        path = os.path.join(self._journal_dir, "timeline.csv")
        new = not os.path.exists(path)
        with open(path, "a", encoding="utf8") as f:
            if new:
                f.write("step,start,end,seconds\n")
            for name, start, end in self._timeline:
                f.write(f"{name},{start:.1f},{end:.1f},{end - start:.1f}\n")
        counts = Counter(name for name, _, _ in self._timeline)
        repeated = [name for name, count in counts.items() if count > 1]
        if repeated:
            verbose("Parallel flow: steps that ran more than once: " + ", ".join(repeated))


@Flow.factory.register()
class ParallelClassic(ParallelMixin, Classic):
    """LibreLane's Classic flow; steps that do not need each other run at the same time."""
