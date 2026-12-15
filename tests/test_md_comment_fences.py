import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(os.environ.get('CCGS_MD_SECTION', Path(__file__).resolve().parents[1] / '.claude/scripts/md-section.sh'))


class CommentFenceTests(unittest.TestCase):
    def invoke(self, command, text, *args, replacement=None):
        with tempfile.TemporaryDirectory() as directory:
            document = Path(directory) / 'design.md'
            document.write_text(text)
            result = subprocess.run(['bash', str(SCRIPT), command, str(document), *args], input=replacement, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            return result.stdout, document.read_text()

    def test_commented_fences_do_not_hide_following_headings(self):
        for fence in ['```example', '~~~~example']:
            with self.subTest(fence=fence):
                output, _ = self.invoke('list', f'# First\n<!--\n{fence}\n-->\n# Second\nKeep me.\n')
                self.assertEqual(output, 'headings\t2\n1\t1\t4\tFirst\n1\t5\t6\tSecond\n')

    def test_extract_stops_before_the_next_real_section(self):
        output, _ = self.invoke('extract', '# First\n<!--\n```\n-->\n# Second\nKeep me.\n', 'First')
        self.assertEqual(output, '# First\n<!--\n```\n-->\n')

    def test_bounded_extract_reaches_late_rules_without_reading_other_sections(self):
        background = "A long unrelated history entry for this design.\n" * 1200
        rules = [f"Rule {index}: preserve committed resources.\n" for index in range(175)]
        body = ["### Resources\n", *rules, "Late rule: refund the entire cost.\n"]
        document = (
            f"# Combat\n## Background\n{background}## Detailed Design\n"
            + "".join(body)
            + "## Acceptance Criteria\nOnly refund half the cost.\n"
        )
        pages = []
        for offset in (0, 80, 160):
            output, unchanged = self.invoke(
                'extract', document, '## Detailed Design',
                '--body', '--offset', str(offset), '--limit', '80',
            )
            self.assertEqual(unchanged, document)
            pages.append(output)
        self.assertEqual("".join(pages), "".join(body))
        self.assertNotIn("unrelated history", "".join(pages))
        self.assertNotIn("Acceptance Criteria", pages[-1])
        self.assertIn("Late rule", pages[-1])

    def test_bounded_extract_counts_heading_unless_body_requested(self):
        document = '# First\nOne\nTwo\n# Second\nThree\n'
        output, _ = self.invoke('extract', document, 'First', '--limit', '1')
        self.assertEqual(output, '# First\n')
        output, _ = self.invoke('extract', document, 'First', '--offset', '2', '--limit', '1')
        self.assertEqual(output, 'Two\n')
        output, _ = self.invoke('extract', document, 'First', '--offset', '3', '--limit', '1')
        self.assertEqual(output, '')

    def test_replace_preserves_the_following_section(self):
        _, updated = self.invoke('replace', '# First\n<!--\n```\n-->\n# Second\nKeep me.\n', 'First', replacement='New first section.\n')
        self.assertEqual(updated, '# First\n\nNew first section.\n\n# Second\nKeep me.\n')

    def test_comment_only_section_remains_empty(self):
        output, _ = self.invoke('status', '# First\n<!--\n```\n-->\n# Second\nKeep me.\n', 'First')
        self.assertIn('EMPTY\t1-4\tFirst\n', output)

    def test_real_fences_still_hide_headings_and_comment_markers(self):
        output, _ = self.invoke('list', '# First\n```\n<!--\n# Hidden\n```\n# Second\nKeep me.\n')
        self.assertEqual(output, 'headings\t2\n1\t1\t5\tFirst\n1\t6\t7\tSecond\n')


if __name__ == '__main__':
    unittest.main()
