import yaml
import unittest

class TestGitlabStack(unittest.TestCase):
    def setUp(self):
        """
        Load the GitLab stack configuration from the YAML file.
        """
        with open('stacks/gitlab-ce.yml', 'r') as f:
            self.config = yaml.safe_load(f)

    def test_gitlab_runner_url_matches_external_url(self):
        """
        Tests that the GitLab Runner's CI_SERVER_URL matches the GitLab service's external_url.
        """
        # Extract the external_url from the gitlab service configuration
        gitlab_config = self.config['services']['gitlab']['environment']['GITLAB_OMNIBUS_CONFIG']
        external_url_line = next((line for line in gitlab_config.split('\n') if 'external_url' in line), None)
        self.assertIsNotNone(external_url_line, "external_url not found in gitlab config")

        expected_url_template = external_url_line.split("'")[1]

        # Extract the CI_SERVER_URL from the gitlab-runner service configuration
        runner_env = self.config['services']['gitlab-runner']['environment']
        ci_server_url_var = next((var for var in runner_env if var.startswith('CI_SERVER_URL=')), None)
        self.assertIsNotNone(ci_server_url_var, "CI_SERVER_URL not found in gitlab-runner environment")

        actual_url = ci_server_url_var.split('=', 1)[1]

        self.assertEqual(expected_url_template, actual_url,
                         "GitLab Runner CI_SERVER_URL does not match GitLab external_url")

if __name__ == '__main__':
    unittest.main()
