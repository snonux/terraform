"""Check that all ECS services can be deployed together on the shared listener.

AWS rejects a second rule with the same priority on a listener, but Terraform
only finds out during apply. This reads the rules from the .tf files instead,
so it needs neither AWS access nor terraform init.

Run: python3 org-buetow-ecs/tests/test_listener_rule_priorities.py
"""

import re
import unittest
from collections import defaultdict
from pathlib import Path

MODULE = Path(__file__).resolve().parents[1]

# Relies on the terraform fmt layout: a top-level block ends with an unindented
# brace, and its own attributes are indented by two spaces.
RULE = re.compile(r'^resource "aws_lb_listener_rule" "(\w+)" \{\n(.*?)^\}', re.M | re.S)

SAMPLE = """
resource "aws_lb_listener_rule" "first" {
  listener_arn = shared
  priority     = 1
}
resource "aws_lb_listener_rule" "second" {
  listener_arn = shared
  priority     = 1 # A comment must not hide the clash
}
resource "aws_lb_listener_rule" "elsewhere" {
  listener_arn = other
  priority     = 1
}
"""


def attribute(body, name):
    return re.search(rf"^  {name} += ([^#\n]+)", body, re.M)[1].strip()


def clashes(source):
    """Return groups of rules that have the same listener and priority.

    Ignores the deploy_* flags: any services may be enabled together, so the
    priorities have to be unique across all rules.
    """
    rules = defaultdict(list)
    for name, body in RULE.findall(source):
        rules[attribute(body, "listener_arn"), attribute(body, "priority")].append(name)
    return [names for names in rules.values() if len(names) > 1]


class ListenerRulePrioritiesTest(unittest.TestCase):
    def test_services_can_be_deployed_together(self):
        source = "\n".join(path.read_text() for path in sorted(MODULE.glob("*.tf")))
        names = [name for name, _ in RULE.findall(source)]
        # Do not pass just because the pattern missed a rule.
        self.assertEqual(len(names), source.count('"aws_lb_listener_rule"'))
        self.assertLessEqual({"anki_https_listener_rule", "gpodder_https_listener_rule"}, set(names))
        self.assertEqual(clashes(source), [])

    def test_only_rules_on_the_same_listener_clash(self):
        self.assertEqual(clashes(SAMPLE), [["first", "second"]])


if __name__ == "__main__":
    unittest.main()
