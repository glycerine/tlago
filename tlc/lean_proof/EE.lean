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
