#!/usr/bin/env bats

# shellcheck source=test/server_helpers.bash
source "${BATS_TEST_DIRNAME:-.}/server_helpers.bash"

bats_require_minimum_version 1.5.0

everything() {
  local options
  options=$(tmux show-options -g)
  grep -vE '@battery_revamped_(percent|status|remain|watts|cycles|health|drain_rate|history|alert_level|snap_pct|snap_ts|detail_ts|[a-z_]+_ts|percent_lock) ' <<<"${options}"
  tmux list-keys
}

@test "entrypoint - git tracks the entry point and the tool as executable" {
  # Arrange
  local modes

  # Act
  modes=$(git -C "${ROOT}" ls-files --stage -- battery-revamped.tmux bin/battery-revamped)

  # Assert
  run awk '$1 != "100755" { bad++ } END { print NR ":" bad + 0 }' <<<"${modes}"
  [[ "${output}" == "2:0" ]]
}

@test "entrypoint - loading binds the popup on M-b and turns the placeholder into its job, which shows the charge" {
  # Arrange
  local keys
  tmux set-option -g @revamped_breakpoints off
  tmux set-option -g status-right '#{battery_percentage} #{battery_remain} #{battery_power_source} end'

  # Act
  load_plugin

  # Assert
  keys=$(prefix_keys)
  run grep -c -x 'M-b' <<<"${keys}"
  [[ "${output}" == "1" ]]
  run tmux show-option -gqv status-right
  [[ "${output}" == "#('${ROOT}/bin/battery-revamped' status percentage) #('${ROOT}/bin/battery-revamped' status remain) #('${ROOT}/bin/battery-revamped' status power_source) end" ]]
  wait_for host_shows "77% 3:10 Bat end"
}

host_walk() {
  while [[ "$#" -ge 2 ]]; do
    command tmux -S "${HOST}" resize-window -t host -x "$1"
    wait_for host_shows "$2" && printf '%s|' "$1"
    shift 2
  done
}

@test "entrypoint - a client draws the full, medium and compact forms as its width crosses the breakpoints" {
  # Arrange
  tmux set-option -g status-right '[#{battery_percentage}][#{battery_remain}][#{battery_cycles}]'
  load_plugin

  # Act
  run host_walk 250 '[77%][3:10][92]' 150 '[77%][3:10][]' 90 '[77%][][]'

  # Assert
  [[ "${output}" == "250|150|90|" ]]
}

@test "entrypoint - a client draws the label at full width, drops it in the medium form and shortens the time at compact width" {
  # Arrange
  tmux set-option -g @battery_revamped_percentage_label B
  tmux set-option -g @battery_revamped_medium 'percentage remain'
  tmux set-option -g @battery_revamped_compact 'percentage remain'
  tmux set-option -g status-right '[#{battery_percentage}][#{battery_remain}]'
  load_plugin

  # Act
  run host_walk 250 '[B 77%][3:10]' 150 '[77%][3:10]' 90 '[77%][3h]'

  # Assert
  [[ "${output}" == "250|150|90|" ]]
}

@test "entrypoint - loading twice changes nothing" {
  # Arrange
  local before after
  tmux set-option -g status-right '#{battery_percentage} end'
  load_plugin
  before=$(everything)

  # Act
  load_plugin

  # Assert
  after=$(everything)
  [[ "${before}" == "${after}" ]]
}

@test "entrypoint - the state icon, the graph, the watts, the cycles and the health reach the status line" {
  # Arrange
  tmux set-option -g @revamped_breakpoints off
  tmux set-option -g status-right '#{battery_icon_status}#{battery_graph} #{battery_cycles} #{battery_health} end'

  # Act
  load_plugin

  # Assert
  wait_for host_shows $'-\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x91\xe2\x96\x91 92'
  wait_for host_shows " 97% end"
}

@test "entrypoint - in the nerd set a label set to nothing on a real server means the default, so every metric keeps its glyph" {
  # Arrange
  tmux set-option -g @revamped_breakpoints off
  tmux set-option -g @battery_revamped_icons nerd
  tmux set-option -g @battery_revamped_percentage_label ''
  tmux set-option -g status-right '#{battery_percentage} end'

  # Act
  load_plugin

  # Assert
  wait_for host_shows $'\xf3\xb0\x81\xb9 77% end'
}

@test "entrypoint - a format given in the environment reaches the status job with its percent signs whole" {
  # Arrange
  tmux set-option -g @revamped_breakpoints off
  tmux set-environment -g BATTERY_REVAMPED_PERCENTAGE_FORMAT 'charge %s%%'
  tmux set-option -g status-right '#{battery_percentage} end'

  # Act
  load_plugin

  # Assert
  wait_for host_shows "charge 77% end"
}

@test "entrypoint - a checkout whose path holds a space, a quote, a hash and a percent sign loads, shows the charge and takes its key" {
  # Arrange
  tmux set-option -g @revamped_breakpoints off
  local copy="${BATS_TEST_TMPDIR}/it's #1 50% plug in"
  mkdir -p "${copy}"
  cp -R "${ROOT}/bin" "${ROOT}/lib" "${ROOT}/battery-revamped.tmux" "${copy}/"
  tmux set-option -g status-right '#{battery_percentage} end'
  load_plugin "${copy}"
  wait_for host_shows "77% end"

  # Act
  press C-b M-b

  # Assert
  wait_for host_shows "Press any key to close."
}

@test "entrypoint - a default key someone else holds is left alone, and one the person names is bound" {
  # Arrange
  local table
  tmux bind-key -T prefix M-b display-message taken
  load_plugin
  table=$(tmux list-keys -T prefix)
  run grep -c 'M-b  *display-message taken' <<<"${table}"
  [[ "${output}" == "1" ]]
  run grep -c 'battery-revamped' <<<"${table}"
  [[ "${output}" == "0" ]]
  tmux bind-key -T prefix x display-message taken-too
  setting popup_key x

  # Act
  load_plugin

  # Assert
  table=$(tmux list-keys -T prefix)
  run grep -c 'battery-revamped. popup' <<<"${table}"
  [[ "${output}" == "1" ]]
}

@test "entrypoint - a key set to off binds nothing" {
  # Arrange
  local table
  setting popup_key off

  # Act
  load_plugin

  # Assert
  table=$(tmux list-keys -T prefix)
  run grep -c 'battery-revamped' <<<"${table}"
  [[ "${output}" == "0" ]]
}

@test "entrypoint - a value of several lines in every option the loader reads keeps apply working and turns the placeholder into its published option" {
  # Arrange
  local loaded loaded_names several=$'/ 8%\n/System/Volumes/VM 3%\n/x 1%'
  loaded_names=$(sh -c '. "$1/lib/state.sh" && printf "%s\n" "${BATTERY_REVAMPED_SETTINGS}" | cut -f 1 && printf "%s\n" ${BATTERY_REVAMPED_LIVE:-}' sh "${ROOT}")
  while IFS= read -r loaded; do
    case "${loaded}" in
    '' | *key* | render) continue ;;
    *) tmux set-option -g "@battery_revamped_${loaded}" "${several}" ;;
    esac
  done <<<"${loaded_names}"
  tmux set-option -g @revamped_breakpoints "${several}"
  tmux set-option -g @battery_revamped_render options
  tmux set-option -g status-right '#{battery_percentage} end'

  # Act
  tmux run-shell "'${ROOT}/battery-revamped.tmux' >'${BATS_TEST_TMPDIR:?}/apply.out' 2>&1; echo \$? >'${BATS_TEST_TMPDIR}/apply.code'"

  # Assert
  run cat "${BATS_TEST_TMPDIR}/apply.code" "${BATS_TEST_TMPDIR}/apply.out"
  [[ "${output}" == "0" ]]
  run tmux show-option -gqv status-right
  [[ "${output}" == '#{?#{e|>=:#{client_width},200},#{E:@battery_revamped_out_percentage},#{?#{e|>=:#{client_width},120},,}} end' ]]
}

@test "entrypoint - a status line of several lines keeps them and has its placeholder replaced" {
  # Arrange
  tmux set-option -g @revamped_breakpoints off
  tmux set-option -g @battery_revamped_render options
  tmux set-option -g status-right $'a\n#{battery_percentage} \\n\nb'

  # Act
  tmux run-shell "'${ROOT}/battery-revamped.tmux' >'${BATS_TEST_TMPDIR}/apply.out' 2>&1; echo \$? >'${BATS_TEST_TMPDIR}/apply.code'"

  # Assert
  run cat "${BATS_TEST_TMPDIR}/apply.code" "${BATS_TEST_TMPDIR}/apply.out"
  [[ "${output}" == "0" ]]
  run tmux -u show-option -gqv status-right
  [[ "${output}" == $'a\n#{E:@battery_revamped_out_percentage} \\n\nb' ]]
}

@test "entrypoint - a plan argument of several lines prints on one line and reaches tmux whole" {
  # Arrange
  local -a shell
  read -r -a shell <<<"${REVAMPED_TEST_SHELL:-sh}"
  local value=$'one\n"two" \\n' script="REVAMPED_LIB=\$1/lib; . \"\${REVAMPED_LIB}/battery.sh\"; BATTERY_REVAMPED_PLAN=; battery_revamped_emit set-option -g @several \"\$2\"; battery_revamped_lines; battery_revamped_json; battery_revamped_send; BATTERY_REVAMPED_PLAN=; battery_revamped_emit set-option -g @again \"\$2\"; battery_revamped_send_each"

  # Act
  TMUX="${TMUX_SOCKET},1,0" run "${shell[@]}" -c "${script}" sh "${ROOT}" "${value}"

  # Assert
  [[ "${lines[0]}" == 'set-option -g @several one\n"two" \\n' ]]
  [[ "${lines[1]}" == '{"bindings":[["set-option","-g","@several","one\n\"two\" \\n"]]}' ]]
  run tmux -u show-option -gqv @several
  [[ "${output}" == "${value}" ]]
  run tmux -u show-option -gqv @again
  [[ "${output}" == "${value}" ]]
}
