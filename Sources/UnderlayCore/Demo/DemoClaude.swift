import Foundation

/// A stand-in for the `claude` command with made-up answers and sessions, for demo mode and tests. It
/// speaks the same formats and knows nothing about the user. The real path never uses it.
public enum DemoClaude {
    /// Writes the command into `folder`, which it also uses to remember what was stopped.
    public static func install(in folder: URL) throws -> ClaudeCommand {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "claude", directoryHint: .notDirectory)
        try Data(script.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path(percentEncoded: false))
        return ClaudeCommand(executable: file, base: [:])
    }

    /// A chat message with one of these words gets that problem instead of an answer: `demo-signed-out`,
    /// `demo-limit`, `demo-offline`, `demo-crash`, `demo-tools`. `demo-long` gets a long answer.
    private static let script = #"""
        #!/bin/zsh -f
        zmodload zsh/datetime
        here=${0:A:h}
        say() { print -r -- "$1" }

        if [[ $1 == agents ]]; then
          now=$EPOCHSECONDS
          review='"state":"blocked"'; tests='"state":"working","status":"busy","pid":4002'
          [[ -e $here/stopped-a1b2c3d4 ]] && review='"state":"stopped"'
          [[ -e $here/stopped-b2c3d4e5 ]] && tests='"state":"stopped"'
          say "[{\"id\":\"b2c3d4e5\",\"sessionId\":\"00000000-0000-4000-8000-000000000002\",\"name\":\"Speed up the tests\",\"cwd\":\"$here/recipes\",\"kind\":\"background\",\"startedAt\":$((now - 1500))000,$tests},"
          say "{\"pid\":4003,\"sessionId\":\"00000000-0000-4000-8000-000000000003\",\"name\":\"website-7c\",\"cwd\":\"$here/website\",\"kind\":\"interactive\",\"startedAt\":$((now - 7300))000,\"status\":\"idle\"},"
          say "{\"id\":\"c3d4e5f6\",\"sessionId\":\"00000000-0000-4000-8000-000000000004\",\"name\":\"Write the release notes\",\"cwd\":\"$here/website\",\"kind\":\"background\",\"startedAt\":$((now - 90000))000,\"state\":\"done\"},"
          say "{\"id\":\"a1b2c3d4\",\"sessionId\":\"00000000-0000-4000-8000-000000000001\",\"name\":\"Review the import of old recipes\",\"cwd\":\"$here/recipes\",\"kind\":\"background\",\"startedAt\":$((now - 400))000,$review,\"future\":{\"x\":1}}]"
          exit 0
        fi

        if [[ $1 == stop ]]; then
          [[ $2 == a1b2c3d4 || $2 == b2c3d4e5 ]] || { print -u2 "No job matching '$2'"; exit 1 }
          : > $here/stopped-$2
          exit 0
        fi

        if [[ $1 != -p ]]; then
          print -P "%BA made-up Claude Code session%b"
          print -r -- "in $PWD"
          print -r -- "Started with: $*"
          print "Type exit to end it."
          while print -n "> "; read -r line; do
            [[ $line == exit ]] && exit 0
            [[ $line == fail ]] && exit 3
            [[ -n $line ]] && print -r -- "This is only a demo. You wrote: $line"
          done
          exit 0
        fi

        session=00000000-0000-4000-8000-0000000000aa
        for ((i = 1; i < $#; i++)); do
          if [[ ${(P)i} == --resume ]]; then
            next=$((i + 1)); session=${(P)next}
            if [[ $session == gone ]]; then
              print -u2 "No conversation found with session ID: gone"
              say '{"type":"result","subtype":"error_during_execution","is_error":true,"session_id":"gone","errors":["No conversation found with session ID: gone"],"startup_failure_reason":"resume_target_not_found"}'
              exit 1
            fi
          fi
        done
        id="\"session_id\":\"$session\""
        turn=0

        fail() { # text, error, api error, status
          say "{\"type\":\"assistant\",\"message\":{\"id\":\"e$turn\",\"content\":[{\"type\":\"text\",\"text\":\"$1\"}]},\"uuid\":\"u$turn\",$id,\"error\":\"$2\"}"
          say "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":true,\"result\":\"$1\",$id,\"api_error\":\"$3\",\"api_error_status\":$4}"
        }

        # Pieces of JSON strings.
        answer=('## A made-up answer\n\n' 'This is a **demo**, so nothing ' 'was sent *anywhere*. ' 'Three things an answer can have:\n\n'
          '- a list, with `inline code`\n' '- a [link](https://example.com) ' 'to a page\n  - and an inner item\n' '1. numbers\n2. too\n\n'
          '```swift\n' 'let greeting = \"Hello\"\n' 'for name in [\"Ada\", \"Grace\"] {\n' '    print(\"\\(greeting), \\(name)!\")\n' '}\n```\n\n'
          'Ask something else, ' 'or start a new chat.')

        while read -r line; do
          [[ $line == *'"control_request"'* ]] && continue
          ((turn++))
          tools='[]'
          [[ $line == *demo-tools* ]] && tools='["Bash"]'
          say "{\"type\":\"system\",\"subtype\":\"init\",$id,\"tools\":$tools,\"mcp_servers\":[]}"
          case $line in
            *demo-signed-out*) fail "Not logged in · Please run /login" authentication_failed no_credential null; continue;;
            *demo-limit*)
              say "{\"type\":\"rate_limit_event\",\"rate_limit_info\":{\"status\":\"rejected\",\"resetsAt\":$((EPOCHSECONDS + 5400))},$id}"
              fail "You've hit your session limit · resets 3:45pm" rate_limit x 429; continue;;
            *demo-offline*)
              for n in 1 2 3; do
                say "{\"type\":\"system\",\"subtype\":\"api_retry\",\"attempt\":$n,\"max_retries\":3,\"error_status\":null,\"error\":\"unknown\",$id}"
                sleep 0.7
              done
              fail "API Error: Connection refused (ECONNREFUSED)" server_error connection_failed null; continue;;
          esac
          sleep 0.3
          say "{\"type\":\"stream_event\",\"event\":{\"type\":\"message_start\",\"message\":{\"id\":\"m$turn\",\"content\":[]}},$id}"
          pieces=("${answer[@]}")
          if [[ $line == *demo-long* ]]; then
            pieces=()
            for ((n = 1; n <= 120; n++)); do pieces+=("Line $n of a long answer, which goes on for a while so that it has to scroll.\\n\\n"); done
          fi
          stopped=
          for piece in "${pieces[@]}"; do
            say "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"$piece\"}},$id}"
            if [[ $line == *demo-crash* ]]; then print -u2 "made-up crash"; exit 7; fi
            # Waiting for a request to stop is also what spreads the answer over time.
            if read -t 0.08 -r request && [[ $request == *interrupt* ]]; then stopped=1; break; fi
          done
          if [[ -n $stopped ]]; then
            say "{\"type\":\"result\",\"subtype\":\"error_during_execution\",\"is_error\":true,$id,\"terminal_reason\":\"aborted_streaming\",\"errors\":[]}"
          else
            say "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"\",$id,\"terminal_reason\":\"completed\"}"
          fi
        done
        """#
}
