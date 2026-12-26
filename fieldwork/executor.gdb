set disable-randomization off
set pagination off
set $active = 0
break ExecLimit
commands
 silent
 if !$active
  set $active = 1
  set $requests = 0
  set $scan = 0
  set $sort = 0
  set $before = 0
 end
 set $requests = $requests + 1
 continue
end
break SeqNext
commands
 silent
 if $active
  if !$scan
   bt 14
  end
  set $scan = $scan + 1
 end
 continue
end
break ExecSort
commands
 silent
 if $active
  set $sort = $sort + 1
 end
 continue
end
break tuplesort_performsort
commands
 silent
 if $active
  set $before = $scan
  bt 8
 end
 continue
end
break ExecEndLimit
commands
 silent
 print node->lstate
 printf "COUNTERS %d %d %d %d\n", $requests, $scan, $sort, $before
 set $active = 0
 continue
end
