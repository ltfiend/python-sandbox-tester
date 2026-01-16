FROM registry.devries.tv/dns-jupyter

USER root

# Install inotify-tools for filesystem monitoring and tcpdump for network monitoring
RUN apt-get update && apt-get install -y --no-install-recommends \
    inotify-tools \
    tcpdump \
    && rm -rf /var/lib/apt/lists/*

# Install Python dependencies for dnsviz-tui
RUN pip install --no-cache-dir \
    "textual>=0.50.0" \
    "dnspython>=2.6.0" \
    "rich>=13.0.0"

# Create directory for sandbox operations
RUN mkdir -p /sandbox /sandbox/scripts /sandbox/workspace /sandbox/logs

# Copy the monitoring and execution scripts
COPY sandbox_monitor.sh /sandbox/sandbox_monitor.sh
RUN chmod +x /sandbox/sandbox_monitor.sh

# Set working directory
WORKDIR /sandbox/workspace

# The entrypoint will run the monitor script
ENTRYPOINT ["/sandbox/sandbox_monitor.sh"]
