import EE.Verdict
import EE.Fairness
import EE.Loops
import EE.Runner
import EE.History

-- Audit the transitive logical dependencies of the main results.
#print axioms EE.Runner.run_correct
#print axioms EE.Runner.run_failure
#print axioms EE.Runner.disabled
#print axioms EE.Runner.restore
#print axioms EE.Runner.selected_iff
#print axioms EE.compile_iff
#print axioms EE.Layout.copy_hidden
#print axioms EE.Layout.reuse
#print axioms EE.compareSubscript_exact
#print axioms EE.accept_partial
#print axioms EE.Machine.execute
#print axioms EE.Machine.Exec.unique
#print axioms EE.History.complete
#print axioms EE.Runner.queue_correct
#print axioms EE.Generator.scan_close

#print axioms EE.Fairness.implementation
#print axioms EE.Fairness.machineClosed
#print axioms EE.Fairness.marks
#print axioms EE.Fairness.noPatchwork
#print axioms EE.Fairness.Profile.compose_exact
#print axioms EE.Fairness.pruneStrong

#print axioms EE.Cycles.homogeneous
#print axioms EE.Cycles.blocking
#print axioms EE.Cycles.check_exact
#print axioms EE.Cycles.Search.execute
#print axioms EE.Cycles.Search.correct
#print axioms EE.Cycles.Product.repeat_bad
#print axioms EE.Cycles.Product.find_bad
#print axioms EE.Cycles.Product.complete
#print axioms EE.Cycles.Input.complete
#print axioms EE.Cycles.closure_exact
#print axioms EE.Cycles.Events.correct
#print axioms EE.Cycles.Unique.correct
#print axioms EE.Cycles.Closure.loop
#print axioms EE.Cycles.Closure.profile_exact
#print axioms EE.Cycles.Table.compare
#print axioms EE.Cycles.Table.complete
#print axioms EE.Cycles.Input.starts
#print axioms EE.Cycles.Actions.encoding
#print axioms EE.Cycles.Model.continuous
#print axioms EE.Cycles.Model.singleton
#print axioms EE.Cycles.Model.complete
#print axioms EE.Cycles.Model.violation
