# Parse the Systems Enumeration table completely before rendering any output.
# Diagnostics go to stderr through a POSIX awk pipe.
BEGIN { BINMODE = 3 }

function trim(value) {
    sub(/^[ \t]+/, "", value)
    sub(/[ \t]+$/, "", value)
    return value
}
function label(value) {
    value = trim(value)
    if (value ~ /^\*\*.*\*\*$/) value = substr(value, 3, length(value) - 4)
    return trim(value)
}
function error(line, message) {
    print FILENAME ":" line ": " message | "cat >&2"
    close("cat >&2")
    failed = 1
}
function escaped(value) {
    gsub(/&/, "\\&amp;", value)
    gsub(/</, "\\&lt;", value)
    gsub(/>/, "\\&gt;", value)
    gsub(/\[/, "\\&#91;", value)
    gsub(/\]/, "\\&#93;", value)
    gsub(/\*/, "\\&#42;", value)
    gsub(/_/, "\\&#95;", value)
    gsub(/`/, "\\&#96;", value)
    return value
}
function completed(system_name) {
    return status[system_name] == "Approved" || status[system_name] == "Implemented"
}
function bar(filled, length_of_bar,    value, k) {
    value = ""
    for (k = 1; k <= length_of_bar; k++) value = value (k <= filled ? "█" : "░")
    return value
}
function render_stages(    stage_count, k, active, state, stage_list, percent) {
    stage_count = split("Concept|Systems Design|Technical Setup|Pre-Production|Production|Polish|Release", stage_list, /[|]/)
    for (k = 1; k <= stage_count; k++)
        if (stage_list[k] == ENVIRON["STAGE"]) active = k
    print "## Stage"
    print ""
    if (!active) print "Stage unset.\n"
    print "| Stage | Progress |"
    print "| --- | --- |"
    for (k = 1; k <= stage_count; k++) {
        state = "Pending"
        if (!active) state = "Unknown"
        else if (k < active) state = "Complete"
        else if (k == active) state = "**Current**"
        if (k == 2 && k == active) {
            percent = count ? int(100 * done / count) : 0
            state = state " · " bar(int(percent / 10), 10) " " (done + 0) " / " count " approved or implemented (" percent "%)"
        }
        printf "| %s | %s |\n", stage_list[k], state
    }
}
function render_tiers(    k, i, j, target, blocked_by, readiness) {
    for (k = 1; k <= tier_count; k++) {
        printf "\n## %s\n\n", escaped(tier_names[k])
        print "| System | Status | Readiness |"
        print "| --- | --- | --- |"
        for (i = 1; i <= count; i++) {
            if (tier[i] != k) continue
            readiness = "—"
            if (status[i] == "Not Started") {
                blocked_by = ""
                for (j = 1; j <= dependency_count[i]; j++) {
                    target = dependency[i, j]
                    if (!completed(target))
                        blocked_by = blocked_by (blocked_by == "" ? "" : ", ") escaped(name[target]) " (" escaped(status[target]) ")"
                }
                readiness = (blocked_by == "" ? "Ready" : "Waits for " blocked_by)
                blocked[i] = (blocked_by != "")
            }
            printf "| %s | %s | %s |\n", escaped(name[i]), escaped(status[i]), readiness
        }
    }
}
# Walk reverse edges from each unfinished system through unfinished dependents.
# A visited set makes cycles safe and counts a dependent once.
function render_dependencies(    i, j, target, cursor, last, listed, seen, queue, downstream, best) {
    for (i = 1; i <= count; i++) {
        if (completed(i)) continue
        queue[1] = i
        seen[i] = i
        last = 1
        for (cursor = 1; cursor <= last; cursor++) {
            target = queue[cursor]
            for (j = 1; j <= dependent_count[target]; j++) {
                if (seen[dependent[target, j]] == i) continue
                seen[dependent[target, j]] = i
                queue[++last] = dependent[target, j]
            }
        }
        for (j = 1; j <= count; j++) {
            if (j != i && seen[j] == i && blocked[j]) {
                reach[i]++
                downstream[i] = downstream[i] (downstream[i] == "" ? "" : ", ") escaped(name[j])
            }
        }
    }
    print "\n## Downstream blocked systems\n"
    while (1) {
        best = 0
        for (i = 1; i <= count; i++)
            if (reach[i] > reach[best]) best = i
        if (!best) break
        if (!listed++) print "| Prerequisite | Blocked descendants |\n| --- | --- |"
        printf "| %s | %d · %s |\n", escaped(name[best]), reach[best], downstream[best]
        reach[best] = 0
    }
    if (!listed) print "None recorded."
}
{
    sub(/\r$/, "")
    if ($0 ~ /^ *(```|~~~)/) {
        fence = (fence ? 0 : 1)
        next
    }
    if (fence) next
    if ($0 !~ /^[ \t]*[|]/) {
        if (header) exit
        next
    }
    row = trim($0)
    sub(/^[|]/, "", row)
    sub(/[|]$/, "", row)
    columns = split(row, values, /[|]/)
    if (!header) {
        system_column = status_column = priority_column = dependency_column = 0
        for (j = 1; j <= columns; j++) {
            heading = tolower(label(values[j]))
            if (heading == "system name" || heading == "name") system_column = j
            if (heading == "status") status_column = j
            if (heading == "priority") priority_column = j
            if (heading == "depends on") dependency_column = j
        }
        if (!system_column) next
        if (!(status_column && priority_column && dependency_column)) {
            error(NR, "systems table requires System Name, Priority, Status, and Depends On columns")
            exit
        }
        header = NR
        width = columns
        next
    }
    if (NR == header + 1 && row ~ /^[ \t:|-]+$/) {
        if (columns != width) error(NR, "invalid systems table separator")
        next
    }
    if (columns != width) {
        error(NR, "expected " width " systems table columns, got " columns)
        next
    }
    system_name = label(values[system_column])
    current_status = label(values[status_column])
    priority = label(values[priority_column])
    if (system_name == "" || priority == "") {
        error(NR, "systems table requires a name and priority in every row")
        next
    }
    if (system_name in id) {
        error(NR, "duplicate system name: " system_name)
        next
    }
    if (current_status == "") {
        error(NR, system_name ": status is missing")
        next
    }
    i = ++count
    id[system_name] = i
    name[i] = system_name
    status[i] = current_status
    source[i] = NR
    if (!(priority in tier_ids)) {
        tier_ids[priority] = ++tier_count
        tier_names[tier_count] = priority
    }
    tier[i] = tier_ids[priority]
    depends[i] = label(values[dependency_column])
    if (completed(i)) done++
}
END {
    if (!header && !failed) error(NR, "systems table not found")
    if (failed) exit 1
    for (i = 1; i <= count; i++) {
        if (depends[i] == "" || depends[i] ~ /^(-|–|—|[Nn]one)$/) continue
        fields = split(depends[i], names, /,/)
        for (j = 1; j <= fields; j++) {
            target_name = label(names[j])
            if (!(target_name in id)) {
                error(source[i], name[i] ": unknown dependency: " target_name)
                continue
            }
            target = id[target_name]
            dependency[i, ++dependency_count[i]] = target
            if (!completed(i)) dependent[target, ++dependent_count[target]] = i
        }
    }
    if (failed) exit 1
    print ENVIRON["MARKER"] "\n# Design Progress\n"
    render_stages()
    if (!count) print "\nNo systems recorded."
    render_tiers()
    render_dependencies()
    printf "\n## ADRs\n\n%s\n", ENVIRON["ADRS"]
}
